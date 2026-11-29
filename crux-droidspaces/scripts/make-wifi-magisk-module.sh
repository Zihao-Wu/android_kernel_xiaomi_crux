#!/usr/bin/env bash
# make-wifi-magisk-module.sh — 把同树编译出的 qca_cld3_wlan.ko 打成标准 Magisk 模块
# 模块通过 systemless overlay 覆盖 /vendor/lib/modules/qca_cld3_wlan.ko，
# 保持原厂 init 的加载时序；不刷 boot，不动 dtb/ramdisk。
set -euo pipefail

WORK="${WORK_D:-<YOUR_PROJECT_DIR>/crux-droidspaces}"
KO="$WORK/out/qca_cld3_wlan.ko"
MAGISK_APK="${MAGISK_APK:-$WORK/../roots/Magisk-v31.1.apk}"
STAGE="$WORK/out/magisk-crux-wifi-fix"
OUTZIP="$WORK/out/crux-wifi-fix-magisk.zip"

[ -f "$KO" ] || { echo "!! 缺少 $KO"; exit 1; }
[ -f "$MAGISK_APK" ] || { echo "!! 缺少 $MAGISK_APK"; exit 1; }

rm -rf "$STAGE"
mkdir -p "$STAGE/META-INF/com/google/android" \
         "$STAGE/vendor/lib/modules"

echo "== 提取 Magisk 官方模块安装器模板 =="
# update-binary 就是 module_installer.sh；updater-script 仅含 #MAGISK 标记。
# 之前用 APK 自身的 OTA update-binary + 完整 updater-script，Magisk App 静态检查不认。
unzip -p "$MAGISK_APK" assets/module_installer.sh \
  > "$STAGE/META-INF/com/google/android/update-binary"
printf '#MAGISK\n' > "$STAGE/META-INF/com/google/android/updater-script"
chmod 755 "$STAGE/META-INF/com/google/android/update-binary"
chmod 644 "$STAGE/META-INF/com/google/android/updater-script"

cat > "$STAGE/module.prop" <<'EOF'
id=crux_wifi_fix
name=CRUX WiFi Fix
version=v1.2
versionCode=3
author=wzh
description=Replace stock 4.14.180 qca_cld3_wlan.ko with a module built from the running 4.14.357 kernel tree. Systemless overlay, no boot flash.
EOF

cat > "$STAGE/customize.sh" <<'EOF'
#!/system/bin/sh
# Magisk 默认会把所有 .sh 设成 0644；这里显式修正脚本权限与 .ko 上下文。
SKIPUNZIP=0
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/vendor/lib/modules/qca_cld3_wlan.ko" 0 0 0644 u:object_r:vendor_file:s0
EOF
chmod 755 "$STAGE/customize.sh"

cat > "$STAGE/post-fs-data.sh" <<'EOF'
#!/system/bin/sh
# 这台 crux 的 /vendor 是独立分区，Magisk 的 vendor/ 目录 magic mount 没有生效。
# 直接用 bind mount 把模块里的 .ko 覆盖到 vendor 路径，仍在 post-fs-data 阶段完成，
# 早于 init.target.rc 里 `on property:vendor.usb.controller=*` 的 insmod。
SRC=/data/adb/modules/crux_wifi_fix/vendor/lib/modules/qca_cld3_wlan.ko
DST=/vendor/lib/modules/qca_cld3_wlan.ko
if [ -f "$SRC" ] && [ -f "$DST" ]; then
  mount -o bind "$SRC" "$DST" 2>/dev/null
  chcon u:object_r:vendor_file:s0 "$DST" 2>/dev/null
fi
exit 0
EOF
chmod 755 "$STAGE/post-fs-data.sh"

cat > "$STAGE/service.sh" <<'EOF'
#!/system/bin/sh
# 兜底：若 post-fs-data 的 bind mount 没成功，或 init 没有自动加载，这里补一次。
SRC=/data/adb/modules/crux_wifi_fix/vendor/lib/modules/qca_cld3_wlan.ko
DST=/vendor/lib/modules/qca_cld3_wlan.ko
if [ -f "$SRC" ] && [ -f "$DST" ] && ! grep -q "qca_cld3_wlan.ko" /proc/mounts 2>/dev/null; then
  mount -o bind "$SRC" "$DST" 2>/dev/null
  chcon u:object_r:vendor_file:s0 "$DST" 2>/dev/null
fi
if ! grep -q '^wlan ' /proc/modules 2>/dev/null; then
  insmod "$DST" 2>/dev/null
fi
exit 0
EOF
chmod 755 "$STAGE/service.sh"

echo "== 安装模块文件 =="
cp -f "$KO" "$STAGE/vendor/lib/modules/qca_cld3_wlan.ko"
chmod 644 "$STAGE/vendor/lib/modules/qca_cld3_wlan.ko"

echo "== 打包 =="
rm -f "$OUTZIP"
( cd "$STAGE" && zip -q -r -9 "$OUTZIP" module.prop customize.sh post-fs-data.sh service.sh META-INF vendor )
ls -lh "$OUTZIP"
shasum -a 256 "$OUTZIP"

echo "== 内容 =="
unzip -l "$OUTZIP"
