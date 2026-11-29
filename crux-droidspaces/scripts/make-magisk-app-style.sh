#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# make-magisk-app-style.sh — 用 Magisk 官方 boot_patch.sh 给原厂 boot.img 打补丁
#
# 与手机上运行 Magisk App「安装 → 选择并修补文件」完全等价：
#   - 使用 APK 内自带的 arm64 magiskboot / magiskinit / magisk / init-ld
#   - LEGACYSAR=true（本机 ro.build.system_root_image=true）
#   - 在 arm64 Linux 容器里执行（这些二进制是 bionic 静态链接，可直接跑）
#
# 产物：out/boot-magisk-stock.img —— 原厂内核 + Magisk，用于先拿到 root
#
# 为什么先拿 root：
#   有了 root 就能屏蔽 MIUI 的 recovery-from-boot 还原，把 recovery 分区当
#   长期试验田，用 adb reboot recovery / adb reboot 自动来回切换，再也不必
#   每次失败都长按电源 15 秒救砖；还能直接读 /sys/fs/pstore 里的崩溃日志。
# ---------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

APK="${APK:-firmware/Magisk-v31.1.apk}"
STOCK="${STOCK:-firmware/boot.img}"
OUT="${OUT:-out/boot-magisk-stock.img}"
IMAGE="${IMAGE:-crux-kbuild:clang}"

[ -f "$APK" ] || { echo "错误：找不到 $APK" >&2; exit 1; }
[ -f "$STOCK" ] || { echo "错误：找不到 $STOCK" >&2; exit 1; }

echo "== 从 APK 解出官方补丁组件 =="
rm -rf magisk-work
mkdir -p magisk-work
unzip -o -q "$APK" \
  "assets/boot_patch.sh" "assets/util_functions.sh" "lib/arm64-v8a/*" \
  -d magisk-work/
L=magisk-work/lib/arm64-v8a
cp -f "$L/libmagiskboot.so" magisk-work/magiskboot
cp -f "$L/libmagisk.so"     magisk-work/magisk
cp -f "$L/libmagiskinit.so" magisk-work/magiskinit
cp -f "$L/libinit-ld.so"    magisk-work/init-ld
chmod 0755 magisk-work/magiskboot magisk-work/magisk magisk-work/magiskinit magisk-work/init-ld
ls -l magisk-work/magiskboot magisk-work/magiskinit | awk '{print "   ",$9,$5}'

echo
echo "== 在容器里执行官方 boot_patch.sh（LEGACYSAR=true）=="
docker run --rm --platform linux/arm64 \
  -v "$PWD/magisk-work":/m:ro \
  -v "$PWD/$STOCK":/in-boot.img:ro \
  -v "$PWD/out":/out \
  "$IMAGE" bash -c '
set -e
cp -a /m/. /w/
cd /w
mv -f assets/boot_patch.sh assets/util_functions.sh ./
cp /in-boot.img ./boot.img
export BOOTMODE=true
export LEGACYSAR=true
export KEEPVERITY=false
export KEEPFORCEENCRYPT=false
export PATCHVBMETAFLAG=false
export RECOVERYMODE=false
sh ./boot_patch.sh ./boot.img
echo "---- 产物 ----"
ls -l new-boot.img
cp -f new-boot.img /out/.boot-magisk-stock.img.tmp
'

mv -f out/.boot-magisk-stock.img.tmp "$OUT"
echo
echo "== 结构自检 =="
python3 - "$OUT" <<'PY'
import struct, sys, hashlib
p = sys.argv[1]
b = open(p, 'rb').read()
assert b[:8] == b'ANDROID!', "不是 Android boot 镜像"
ks, ka, rs, ra, ss, sa, tags, ps, hv, osv = struct.unpack_from('<10I', b, 8)
area = b[ps:ps+ks]
n = struct.unpack_from('<I', area, 16)[0]
img = area[20:20+n]
off = ps + ((ks + ps - 1)//ps)*ps
rd = b[off:off+rs]
print(f"  file={len(b)} page={ps} hv={hv} kernel_size={ks} ramdisk_size={rs}")
print(f"  Image={n} dtb={ks-20-n} magic={img[0x38:0x3c]!r}")
print(f"  ramdisk head={rd[:2].hex()} (1f8b=gzip, 3035=cpio)")
print(f"  skip_initramfs={img.count(b'skip_initramfs')} want_initramfs={img.count(b'want_initramfs')}")
print(f"  AVB footer={b[-64:-60]!r}")
PY
echo
ls -lh "$OUT"
