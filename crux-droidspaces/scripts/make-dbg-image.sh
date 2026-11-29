#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# make-dbg-image.sh — 造一个「取证 + 试挂 system」的调试镜像
#
# 组成：我们的内核(out/Image) + 极简 busybox initramfs(scripts/dbg-init.sh)
# 产物：out/recovery-dbg.img（刷 recovery 分区，刷坏也不影响正常开机）
#
# 用法：
#   ./scripts/make-dbg-image.sh
#   ./scripts/flash-part.sh recovery out/recovery-dbg.img   # 或手动 fastboot
#   adb reboot recovery                                     # 进 recovery 验证
#   # 起来后：adb shell cat /crux-dbg.log
# ---------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=out
ROOT="$OUT/dbgroot"
BB="$OUT/busybox-arm64"

[ -f "$OUT/Image" ] || { echo "错误：$OUT/Image 不存在，先编内核" >&2; exit 1; }

if [ ! -s "$BB" ]; then
  echo "== 取静态 busybox (arm64) =="
  docker run --rm --platform linux/arm64 debian:bookworm-slim sh -c \
    'apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq busybox-static >/dev/null 2>&1 && cat /bin/busybox' > "$BB"
fi

SZ=$(stat -f%z "$BB" 2>/dev/null || stat -c%s "$BB")
MAGIC=$(xxd -l 4 -p "$BB")
echo "busybox: $SZ 字节  magic=$MAGIC"
[ "$MAGIC" = "7f454c46" ] || { echo "!! busybox 不是 ELF" >&2; rm -f "$BB"; exit 1; }

rm -rf "$ROOT"
mkdir -p "$ROOT/bin"
cp -f "$BB" "$ROOT/bin/busybox"
chmod 0755 "$ROOT/bin/busybox"
cp -f scripts/dbg-init.sh "$ROOT/init"
chmod 0755 "$ROOT/init"

python3 scripts/mk-cpio.py "$ROOT" "$OUT/dbg-initrd.cpio"
gzip -9 -n -c "$OUT/dbg-initrd.cpio" > "$OUT/dbg-initrd.cpio.gz"
echo "initramfs: $(stat -f%z "$OUT/dbg-initrd.cpio.gz" 2>/dev/null || stat -c%s "$OUT/dbg-initrd.cpio.gz") 字节(gz)"

REC="firmware/crux_images_V12.0.5.0.QFXCNXM_20201124.0000.00_10.0_cn/images/recovery.img"
[ -f "$REC" ] || { echo "错误：找不到原厂 recovery.img" >&2; exit 1; }

python3 scripts/pack-boot.py --stock "$REC" --image "$OUT/Image" \
  --ramdisk "$OUT/dbg-initrd.cpio.gz" --out "$OUT/recovery-dbg.img"

echo
echo "== boot 版（要改 skip_initramfs，否则 aboot 会让内核跳过 ramdisk）=="
python3 scripts/patch-skip-initramfs.py "$OUT/Image" "$OUT/Image-dbg.bin"
python3 scripts/pack-boot.py --stock "${BOOT_TEMPLATE:-firmware/boot.img}" \
  --image "$OUT/Image-dbg.bin" --ramdisk "$OUT/dbg-initrd.cpio.gz" \
  --out "$OUT/boot-dbg.img"

echo
echo "== 结构自检 =="
python3 - "$OUT/recovery-dbg.img" <<'PY'
import struct, sys
b = open(sys.argv[1], 'rb').read()
assert b[:8] == b'ANDROID!'
ks, ka, rs, ra, ss, sa, tags, ps, hv, osv = struct.unpack_from('<10I', b, 8)
area = b[ps:ps+ks]
assert area[:16] == b'UNCOMPRESSED_IMG'
n = struct.unpack_from('<I', area, 16)[0]
print(f"  file={len(b)} page={ps} kernel_size={ks} ramdisk_size={rs}")
print(f"  Image={n} dtb={ks-20-n}  Image magic={area[20+0x38:20+0x3c]!r}")
off = ps + ((ks + ps - 1)//ps)*ps
rd = b[off:off+rs]
print(f"  ramdisk head={rd[:2].hex()} (1f8b=gzip)")
print(f"  AVB footer={b[-64:-60]!r}")
PY
