#!/usr/bin/env bash
#
# inner-mkboot.sh —— 在 arm64 容器内执行：把新内核 + Magisk 打成可刷的 boot.img
#
# 为什么不用官方 boot_patch.sh：
#   它依赖 Android 的 getprop / resetprop / busybox 环境，在 Debian 容器里跑不通。
#   这里精确复刻 boot_patch.sh 的关键步骤（顺序与 magiskboot 参数一致）：
#     unpack → 换 kernel → LEGACYSAR 补丁 → 造 ramdisk → repack
#
# 关于 LEGACYSAR：
#   本机 ro.build.system_root_image=true 且 boot.img 的 ramdisk_size=0，
#   属 stock A-only legacy SAR（boot_patch.sh 原注释即点名此场景）。
#   aboot 会往 cmdline 追加 skip_initramfs 让内核忽略空 ramdisk、直接挂 system。
#   把它改成 want_initramfs（等长 15 字节），内核才会用我们塞进去的 ramdisk。
#
# 入参：IMAGE_P（新内核 Image）、OUT_P（输出路径）
set -euo pipefail
export LC_ALL=C

: "${IMAGE_P:?}" "${OUT_P:?}"

WORK=/work
APK="$WORK/root-magisk/apk"
STOCK="$WORK/firmware/boot.img"
WD=/tmp/mkboot

rm -rf "$WD"
mkdir -p "$WD"
cd "$WD"

# ---------------------------------------------------------------- 取 Magisk 组件
# APK 里以 .so 形式打包（避免被 Play 保护劫持），运行时才改名
cp "$APK/lib/arm64-v8a/libmagiskboot.so" magiskboot
cp "$APK/lib/arm64-v8a/libmagiskinit.so" magiskinit
cp "$APK/lib/arm64-v8a/libmagisk.so"     magisk
cp "$APK/lib/arm64-v8a/libinit-ld.so"    init-ld
chmod 755 magiskboot magiskinit magisk init-ld
echo "Magisk 组件："
for f in magiskboot magiskinit magisk init-ld; do
  printf '  %-12s %s bytes\n' "$f" "$(stat -c%s "$f")"
done

# ---------------------------------------------------------------- 解包
cp "$STOCK" boot.img
echo
echo "== 解包原厂 boot.img =="
./magiskboot unpack boot.img 2>&1 | sed 's/^/  /'
[ -f kernel ] || { echo "!! 解包失败，无 kernel"; exit 1; }
echo "  kernel 区 = $(stat -c%s kernel) B（含 20B UNCOMPRESSED_IMG 头）"
echo "  kernel_dtb = $(stat -c%s kernel_dtb) B"

python3 - <<'PY'
import struct
a = open('kernel','rb').read(20)
assert a[:16] == b'UNCOMPRESSED_IMG', '原 kernel 不是 UNCOMPRESSED_IMG 包装'
n = struct.unpack('<I', a[16:20])[0]
print(f"  包装头声明 Image={n} B")
PY

# ---------------------------------------------------------------- 换成新内核
echo
echo "== 替换内核 =="
python3 - "$IMAGE_P" <<'PY'
import struct, sys
img = open(sys.argv[1], 'rb').read()
if img[:4] == b'\x1f\x8b':
    sys.exit('错误：传入的是 gzip 内核，需要未压缩 Image')
assert img[0x38:0x3c] == b'ARM\x64', '不是 arm64 Image（0x38 处缺 magic）'
# 复原高通包装：UNCOMPRESSED_IMG + u32(Image 长度) + Image
out = b'UNCOMPRESSED_IMG' + struct.pack('<I', len(img)) + img
open('kernel', 'wb').write(out)
print(f"  新 kernel 区 = {len(out)} B（Image {len(img)} B）")
PY

# ---------------------------------------------------------------- LEGACYSAR 补丁
echo
echo "== LEGACYSAR：skip_initramfs -> want_initramfs =="
# 出现次数：原厂 Image 1 处，本次编译 2 处（GCC 未合并重复字面量）。
# hexpatch 会替换全部匹配，语义上都变成 want_initramfs，属预期。
# 断言只要求 >=1（否则说明内核没编 __setup("skip_initramfs")，ramdisk 不会被使用）。
CNT_BEFORE=$(python3 -c "print(open('kernel','rb').read().count(b'skip_initramfs'))")
WANT_BEFORE=$(python3 -c "print(open('kernel','rb').read().count(b'want_initramfs'))")
echo "  替换前 skip_initramfs: $CNT_BEFORE 处, want_initramfs: $WANT_BEFORE 处"
if [ "$CNT_BEFORE" -lt 1 ]; then
  echo "!! 内核里没有 skip_initramfs 字符串，Magisk 的 ramdisk 不会被启用。"
  echo "   请检查 CONFIG_BLK_DEV_INITRD=y。停止。"
  exit 1
fi
./magiskboot hexpatch kernel \
  736B69705F696E697472616D667300 \
  77616E745F696E697472616D667300
CNT_AFTER=$(python3 -c "print(open('kernel','rb').read().count(b'skip_initramfs'))")
CNT_WANT=$(python3 -c "print(open('kernel','rb').read().count(b'want_initramfs'))")
echo "  替换后 skip_initramfs=$CNT_AFTER  want_initramfs=$CNT_WANT (原有 $WANT_BEFORE 处来自 fs/proc/cmdline.c)"
if [ "$CNT_AFTER" -ne 0 ] || [ "$CNT_WANT" -ne "$((CNT_BEFORE + WANT_BEFORE))" ]; then
  echo "!! 替换不完整，停止"
  exit 1
fi

# ---------------------------------------------------------------- 造 ramdisk
echo
echo "== 构造 Magisk ramdisk（原厂 ramdisk_size=0，从零建）=="
./magiskboot compress=xz magisk magisk.xz
./magiskboot compress=xz init-ld init-ld.xz
echo "  magisk.xz=$(stat -c%s magisk.xz) init-ld.xz=$(stat -c%s init-ld.xz)"

# 不设 PREINITDEVICE：交给 magiskinit 开机自行探测，写错比不写更危险
cat > config <<EOF
KEEPVERITY=true
KEEPFORCEENCRYPT=true
RECOVERYMODE=false
VENDORBOOT=false
EOF

./magiskboot cpio ramdisk.cpio \
  "add 0750 init magiskinit" \
  "mkdir 0750 overlay.d" \
  "mkdir 0750 overlay.d/sbin" \
  "add 0644 overlay.d/sbin/magisk.xz magisk.xz" \
  "add 0644 overlay.d/sbin/init-ld.xz init-ld.xz" \
  "patch" \
  "mkdir 000 .backup" \
  "add 000 .backup/.magisk config"
echo "  ramdisk.cpio=$(stat -c%s ramdisk.cpio) B"

# ---------------------------------------------------------------- 重打包
echo
echo "== 重打包 =="
./magiskboot repack boot.img new-boot.img 2>&1 | sed 's/^/  /'
[ -f new-boot.img ] || { echo "!! repack 失败"; exit 1; }

mkdir -p "$(dirname "$OUT_P")"
cp -f new-boot.img "$OUT_P"
echo "  输出 $OUT_P ($(stat -c%s "$OUT_P") B)"

# ---------------------------------------------------------------- 结构自检
echo
echo "== 自检 =="
./magiskboot unpack new-boot.img -f check 2>/dev/null || ./magiskboot unpack new-boot.img 2>&1 | sed 's/^/  /'
python3 - <<'PY'
import struct
d = open('new-boot.img','rb').read()
ks, ka, rs, ra, ss, sa, tags, page, hv, osv = struct.unpack('<10I', d[8:48])
print(f"  kernel_size ={ks}")
print(f"  ramdisk_size={rs}   ramdisk_addr={ra:#x}")
print(f"  pagesize={page} hdr_v={hv}")
area = d[page:page+ks]
print(f"  kernel 前缀 = {area[:16]!r}")
assert area[:16] == b'UNCOMPRESSED_IMG', 'kernel 包装丢失！'
n = struct.unpack('<I', area[16:20])[0]
print(f"  包装头声明 Image={n} B  (实际剩余 {ks-20} B, 含 dtb)")
assert rs > 0, 'ramdisk 未写入！'
print("  ✅ 结构自检通过")
PY
