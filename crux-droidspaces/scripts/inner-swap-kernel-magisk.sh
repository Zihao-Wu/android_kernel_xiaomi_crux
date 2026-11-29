#!/usr/bin/env bash
# inner-swap-kernel-magisk.sh — 在 arm64 容器内执行
# 以「已验证能开机的 boot-v3real-magisk.img」为基底，只替换 kernel：
#   unpack → 换 kernel(新Image+UNCOMPRESSED_IMG包装) → skip_initramfs→want_initramfs → repack
# Magisk ramdisk / dtb / cmdline 全部继承基底，改动最小，风险最低。
set -euo pipefail
export LC_ALL=C

BASE="$WORK/base-magisk.img"       # 已验证能开机的带 Magisk boot
IMAGE_P="${IMAGE_P:?}"             # 新内核 Image
OUT_P="${OUT_P:?}"
MAGISKBOOT="$WORK/magisk-work/magiskboot"

WD=/tmp/swapkernel
rm -rf "$WD"; mkdir -p "$WD"; cd "$WD"
cp -f "$MAGISKBOOT" ./magiskboot
chmod 755 magiskboot
cp -f "$BASE" boot.img

echo "== 解包基底(带 Magisk) =="
./magiskboot unpack boot.img 2>&1 | sed 's/^/  /'
[ -f kernel ] || { echo "!! 解包失败"; exit 1; }
[ -f ramdisk.cpio ] || { echo "!! 无 Magisk ramdisk，基底不对"; exit 1; }
echo "  原 kernel=$(stat -c%s kernel) B, ramdisk.cpio=$(stat -c%s ramdisk.cpio) B, kernel_dtb=$(stat -c%s kernel_dtb 2>/dev/null || echo 0) B"

echo "== 替换 kernel(新 Image) =="
python3 - "$IMAGE_P" <<'PY'
import struct, sys
img = open(sys.argv[1], 'rb').read()
assert img[0x38:0x3c] == b'ARM\x64', '不是 arm64 Image'
assert img[:4] != b'\x1f\x8b', '是 gzip 内核，需未压缩 Image'
# 高通包装：UNCOMPRESSED_IMG + u32(Image 长度) + Image
out = b'UNCOMPRESSED_IMG' + struct.pack('<I', len(img)) + img
open('kernel', 'wb').write(out)
print(f"  新 kernel 区={len(out)} B (Image={len(img)} B)")
PY

echo "== LEGACYSAR: skip_initramfs -> want_initramfs =="
CB=$(python3 -c "print(open('kernel','rb').read().count(b'skip_initramfs'))")
WB=$(python3 -c "print(open('kernel','rb').read().count(b'want_initramfs'))")
echo "  替换前 skip=$CB want=$WB"
[ "$CB" -ge 1 ] || { echo "!! 无 skip_initramfs"; exit 1; }
./magiskboot hexpatch kernel \
  736B69705F696E697472616D667300 \
  77616E745F696E697472616D667300
CA=$(python3 -c "print(open('kernel','rb').read().count(b'skip_initramfs'))")
WA=$(python3 -c "print(open('kernel','rb').read().count(b'want_initramfs'))")
echo "  替换后 skip=$CA want=$WA"
[ "$CA" -eq 0 ] && [ "$WA" -eq "$((CB+WB))" ] || { echo "!! hexpatch 不完整"; exit 1; }

echo "== repack =="
./magiskboot repack boot.img new-boot.img 2>&1 | sed 's/^/  /'
[ -f new-boot.img ] || { echo "!! repack 失败"; exit 1; }
mkdir -p "$(dirname "$OUT_P")"
cp -f new-boot.img "$OUT_P"
echo "  输出 $OUT_P ($(stat -c%s "$OUT_P") B)"

echo "== 自检 =="
python3 - <<'PY'
import struct
d = open('new-boot.img','rb').read()
ks, ka, rs, ra, ss, sa, tags, page, hv, osv = struct.unpack('<10I', d[8:48])
print(f"  kernel_size={ks} ramdisk_size={rs} page={page} hdr_v={hv}")
area = d[page:page+ks]
assert area[:16] == b'UNCOMPRESSED_IMG', 'kernel 包装丢失'
n = struct.unpack('<I', area[16:20])[0]
print(f"  包装头 Image={n} B")
assert rs > 0, 'Magisk ramdisk 丢失'
# 新内核里应有 qcacld 符号
cnt = d.count(b'wlan_hdd') + d.count(b'qdf_status') + d.count(b'hdd_init')
print(f"  qcacld 符号计数={cnt}")
assert cnt > 10, 'WiFi 驱动没编进内核'
print("  ✅ 自检通过")
PY
