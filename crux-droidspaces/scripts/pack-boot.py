#!/usr/bin/env python3
"""
pack-boot.py — 为小米 9 Pro 5G (crux, SM8150) 重打包 boot.img / recovery.img

背景（实测 firmware/boot.img 与 recovery.img 结构）：
  header v1, pagesize=4096
  boot.img      : ramdisk_size=0        （纯 system-as-root）
  recovery.img  : ramdisk_size=14789758 （与 boot.img 内核区逐字节相同，多一个 gzip ramdisk）
  kernel 区 = "UNCOMPRESSED_IMG"(16B) + u32(Image 字节数) + Image + 追加 dtb(s)

  高通 aboot 用那 4 字节算出 dtb 偏移，所以打包时必须写对，
  否则 dtb 校验失败 → 直接回 fastboot（参见 KernelPatch issue #72/#73）。

  镜像尾部布局：... 载荷 | vbmeta(AVB0) | 零填充 | footer(AVbf, 64B)

用法：
  # 1) 自检：用原厂 Image 重打包 boot.img，应与原文件逐字节一致
  ./scripts/pack-boot.py --stock firmware/boot.img \
      --image firmware/boot_stock_Image.bin --out out/boot-selftest.img --verify
  # 同理验 recovery.img（顺便验证 ramdisk 原样保留逻辑）

  # 2) 正式打包 boot
  ./scripts/pack-boot.py --stock firmware/boot.img \
      --image out/Image --out out/boot-new.img

  # 3) 打 recovery 测试镜像（内核坏掉也不影响正常开机）
  ./scripts/pack-boot.py --stock <ROM>/images/recovery.img \
      --image out/Image --out out/recovery-test.img
"""
import argparse
import os
import struct
import sys

MAGIC = b"ANDROID!"
UNCOMPRESSED_MAGIC = b"UNCOMPRESSED_IMG"
PAGE = 4096
KERNEL_HDR = 20  # 16 字节 magic + 4 字节长度

HDR_FIELDS = ["ksize", "kaddr", "rsize", "raddr",
              "ssize", "saddr", "tags", "page", "hv", "osv"]


def aligned(n, page=PAGE):
    return (n + page - 1) // page * page


def parse_header(raw, path):
    if raw[:8] != MAGIC:
        sys.exit(f"错误：{path} 不是 Android boot image")
    vals = struct.unpack("<10I", raw[8:48])
    return dict(zip(HDR_FIELDS, vals))


def split_kernel_area(area):
    """返回 (image_bytes, dtb_tail, wrapped)"""
    if area[:16] == UNCOMPRESSED_MAGIC:
        img_len = struct.unpack("<I", area[16:20])[0]
        img = area[KERNEL_HDR:KERNEL_HDR + img_len]
        tail = area[KERNEL_HDR + img_len:]
        return img, tail, True
    return area, b"", False


def build_area(image, dtb_tail, wrapped=True):
    if not wrapped:
        return image
    return UNCOMPRESSED_MAGIC + struct.pack("<I", len(image)) + image + dtb_tail


def parse_avb(raw):
    """返回 dict(vbmeta, orig_size, vbmeta_offset, target_size) 或 None"""
    if len(raw) < 64 or raw[-64:-60] != b"AVBf":
        return None
    footer = raw[-64:]
    orig_size = struct.unpack(">Q", footer[0x0C:0x14])[0]
    vb_off = struct.unpack(">Q", footer[0x14:0x1C])[0]
    vb_size = struct.unpack(">Q", footer[0x1C:0x24])[0]
    vbmeta = raw[vb_off:vb_off + vb_size]
    return dict(footer=footer, orig_size=orig_size, vbmeta=vbmeta,
                vbmeta_offset=vb_off, target_size=len(raw))


def rebuild_avb(avb, image_end, target):
    """把 AVB 区按新的载荷长度重建（哈希保持原样；解锁 BL 不校验）"""
    footer = bytearray(avb["footer"])
    struct.pack_into(">Q", footer, 0x0C, image_end)   # original_image_size
    struct.pack_into(">Q", footer, 0x14, image_end)   # vbmeta_offset
    region_len = target - image_end
    need = region_len - len(avb["vbmeta"]) - 64
    if need < 0:
        sys.exit(f"错误：镜像区已超出分区（image_end={image_end} target={target}）")
    return bytes(avb["vbmeta"]) + b"\x00" * need + bytes(footer)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stock", required=True, help="原厂 boot.img / recovery.img（模板）")
    ap.add_argument("--image", required=True, help="新内核 Image（未压缩）")
    ap.add_argument("--out", required=True)
    ap.add_argument("--pad-to", type=int, default=None,
                    help="补零到指定字节数（默认沿用原文件大小）")
    ap.add_argument("--ramdisk", default=None,
                    help="替换 ramdisk（gzip/cpio 原始字节）。不给则原样保留原厂 ramdisk")
    ap.add_argument("--cmdline", default=None,
                    help="替换 boot header 里的 cmdline（默认原样保留）")
    ap.add_argument("--dtb", default=None,
                    help="替换 kernel 段尾部的 dtb（原始追加格式：多个 dtb 直接首尾相接）。"
                         "不给则原样保留原厂 dtb")
    ap.add_argument("--verify", action="store_true",
                    help="与原文件逐字节比对（自检模式）")
    a = ap.parse_args()

    raw = open(a.stock, "rb").read()
    st = parse_header(raw, a.stock)
    ps = st["page"]

    avb = parse_avb(raw)
    # 真实载荷末尾：AVB footer 的 original_image_size 最权威。
    # 不能只按 header 的 kernel/ramdisk/second 相加去切 —— 高通在 ramdisk
    # 之后还会追加 dtb 段（crux 的 recovery.img 就多出约 4MB），按 header
    # 切会把这部分丢掉或错位。
    payload_end = avb["orig_size"] if avb else len(raw)

    # 内核区末尾用「累计对齐」：align(page + kernel_size)。
    # 原厂 boot.img 的 original_image_size = 39895040 = align(4096+39889017)，
    # 而 4096 + align(39889017) = 39897088，两者差一页 —— 用后者会算错。
    k_off = ps
    k_end = aligned(k_off + st["ksize"], ps)
    if k_end > payload_end:
        sys.exit(f"错误：kernel 区末尾 {k_end} 超出载荷末尾 {payload_end}")

    area = raw[k_off:k_off + st["ksize"]]
    tail_payload = raw[k_end:payload_end]      # ramdisk + second + dtb，原样保留
    print(f"原厂: page={ps} header_v={st['hv']} kernel_size={st['ksize']}")
    print(f"      载荷末尾={payload_end} 内核区后附带={len(tail_payload)/1048576:.2f}MB "
          f"ramdisk_hdr={st['rsize']} second_hdr={st['ssize']}")

    img, dtb_tail, wrapped = split_kernel_area(area)
    print(f"      Image={len(img)/1048576:.2f}MB dtb尾={len(dtb_tail)/1048576:.2f}MB 包装={wrapped}")

    new = open(a.image, "rb").read()
    if new[:4] == b"\x1f\x8b":
        sys.exit("错误：传入的是 gzip 内核，需要未压缩的 Image")
    if new[0x38:0x3c] != b"ARM\x64":
        print(f"警告：Image 0x38 处不是 ARM64 magic（得到 {new[0x38:0x3c]!r}）")

    if a.dtb is not None:
        nd = open(a.dtb, "rb").read()
        if nd[:4] != b"\xd0\x0d\xfe\xed":
            sys.exit(f"错误：{a.dtb} 不是 dtb（magic={nd[:4]!r}）")
        cnt = 0
        off = 0
        while off + 8 <= len(nd) and nd[off:off+4] == b"\xd0\x0d\xfe\xed":
            ts = struct.unpack(">I", nd[off+4:off+8])[0]
            if ts <= 0 or off + ts > len(nd):
                break
            cnt += 1
            off += ts
        if off != len(nd):
            print(f"     警告：dtb 尾部有 {len(nd)-off}B 非 dtb 数据（共识别 {cnt} 个）")
        print(f"     dtb 替换: 原 {len(dtb_tail)}B -> 新 {len(nd)}B（{cnt} 个 dtb）")
        dtb_tail = nd

    new_area = build_area(new, dtb_tail, wrapped)
    hdr = bytearray(raw[:ps])
    struct.pack_into("<I", hdr, 8, len(new_area))

    if a.cmdline is not None:
        cb = a.cmdline.encode() + b"\x00"
        if len(cb) > 512:
            sys.exit(f"错误：cmdline 过长（{len(cb)} > 512）")
        hdr[64:576] = cb + b"\x00" * (512 - len(cb))
        print(f"     cmdline 已替换: {a.cmdline[:80]}")

    pad = aligned(len(new_area), ps) - len(new_area)

    if a.ramdisk is not None:
        rd = open(a.ramdisk, "rb").read()
        # 原厂 ramdisk 之后的余量（second + 额外 dtb 段）原样保留
        rest = tail_payload[aligned(st["rsize"], ps):] if st["rsize"] else tail_payload
        struct.pack_into("<I", hdr, 16, len(rd))
        rpad = aligned(len(rd), ps) - len(rd)
        out = bytes(hdr) + new_area + b"\x00" * pad + rd + b"\x00" * rpad + rest
        print(f"     ramdisk 替换: {st['rsize']} -> {len(rd)}  其后保留 {len(rest)}B")
    else:
        out = bytes(hdr) + new_area + b"\x00" * pad + tail_payload

    target = a.pad_to if a.pad_to is not None else len(raw)
    if avb:
        print(f"AVB: vbmeta={len(avb['vbmeta'])}B 原载荷长度={avb['orig_size']} 分区={avb['target_size']}")
        out += rebuild_avb(avb, len(out), target)
    elif len(out) < target:
        out += b"\x00" * (target - len(out))

    open(a.out, "wb").write(out)
    print(f"写入 {a.out}: {len(out)/1048576:.1f}MB "
          f"(kernel_size={len(new_area)} ramdisk_size={st['rsize']})")

    if a.verify:
        if out == raw:
            print("自检通过：重打包结果与原文件逐字节一致")
        else:
            print("自检失败：与原文件不一致")
            for i in range(min(len(out), len(raw))):
                if out[i] != raw[i]:
                    print(f"  首个差异在 offset {i:#x} "
                          f"(原 {raw[i]:#x} → 新 {out[i]:#x})")
                    break
            else:
                print(f"  长度不同：原 {len(raw)} vs 新 {len(out)}")
            sys.exit(1)


if __name__ == "__main__":
    main()
