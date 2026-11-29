#!/usr/bin/env bash
#
# make-images.sh —— 从 out/Image 生成两份待刷镜像
#
#   out/boot-new.img      内核写进 boot 分区（最终形态，ramdisk_size=0）
#   out/recovery-test.img 内核写进 recovery 分区（带原厂 14MB ramdisk）
#
# 为什么要 recovery-test：
#   boot 分区是唯一的启动路径，内核一坏整机黑屏，只能长按电源 15 秒再手动
#   进 fastboot。而 recovery 分区独立，刷坏了正常开机完全不受影响（不按
#   音量上就不会进 recovery），能反复试错。验证流程：
#     1) fastboot flash recovery out/recovery-test.img
#     2) 音量上 + 电源 → 若出现 recovery 界面，说明内核起来了
#     3) 确认后再 fastboot flash boot out/boot-new.img
#
# 用法：
#   ./scripts/make-images.sh                    # 用 out/Image
#   ./scripts/make-images.sh out/Image
set -euo pipefail

cd "$(dirname "$0")/.."
IMG="${1:-out/Image}"
REC="firmware/crux_images_V12.0.5.0.QFXCNXM_20201124.0000.00_10.0_cn/images/recovery.img"

[ -f "$IMG" ] || { echo "错误：找不到 $IMG" >&2; exit 1; }
[ -f "$REC" ] || { echo "错误：找不到原厂 recovery.img: $REC" >&2; exit 1; }

echo "################ 1/2  boot（内核单飞） ################"
python3 scripts/pack-boot.py --stock firmware/boot.img --image "$IMG" --out out/boot-new.img

echo
echo "################ 2/2  recovery（安全测试） ################"
python3 scripts/pack-boot.py --stock "$REC" --image "$IMG" --out out/recovery-test.img

echo
echo "################ 结构自检 ################"
python3 - <<'PY'
import struct, os
for p in ["out/boot-new.img", "out/recovery-test.img"]:
    b = open(p, 'rb').read(4096)
    ks, ka, rs, ra = struct.unpack_from('<4I', b, 8)
    ps = struct.unpack_from('<I', b, 8 + 7*4)[0]
    f = open(p, 'rb')
    f.seek(ps)
    k = f.read(ks)
    ln = struct.unpack_from('<I', k, 16)[0]
    ok_magic = k[:16] == b'UNCOMPRESSED_IMG'
    img_magic = k[20+0x38:20+0x3c]
    dtb = ks - 20 - ln
    print(f"{p}")
    print(f"   file={os.path.getsize(p)/1048576:.0f}MB kernel_size={ks} ramdisk_size={rs}")
    print(f"   UNCOMPRESSED_IMG={ok_magic}  u32_len={ln}  dtb_tail={dtb}  Image_magic={img_magic}")
PY

echo
echo "验证顺序："
echo "  A. ./scripts/flash-part.sh recovery out/recovery-test.img    # 先测，坏了不影响开机"
echo "     然后 音量上+电源 看能否进 recovery"
echo "  B. 确认内核没问题后："
echo "     ./scripts/flash-part.sh boot out/boot-new.img --expect 4.14.357"
