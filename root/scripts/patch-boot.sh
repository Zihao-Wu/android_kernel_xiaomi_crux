#!/bin/sh
# 用 Magisk 25.2 修补小米 9 Pro (crux) 开发版 21.8.2 的 boot.img
# 用法：./patch-boot.sh <原始boot.img> [输出img]
# 输出默认：<原始boot目录>/new-boot.img
#
# 前提：magisk-25.2/ 目录与本脚本同级，且包含全部工具（尤其 magisk64）。
# 原始 boot 必须从 ROM 包提取：unzip -p miui_CRUX_21.8.2_eee85070c4_11.0.zip boot.img > boot.img

set -e

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TOOLS="$SCRIPT_DIR/../magisk-25.2"

BOOTIMAGE=$1
[ -z "$BOOTIMAGE" ] && { echo "用法: $0 <boot.img> [输出.img]"; exit 1; }
[ -f "$BOOTIMAGE" ] || { echo "找不到 boot.img: $BOOTIMAGE"; exit 1; }
OUT=${2:-$(dirname "$BOOTIMAGE")/new-boot.img}

# 把绝对路径转成工具目录能访问的；boot_patch.sh 会在自己的目录里 unpack
BOOTIMAGE=$(cd "$(dirname "$BOOTIMAGE")" && pwd)/$(basename "$BOOTIMAGE")

echo "== 检查工具 =="
for f in magiskboot magiskinit magisk64 magiskpolicy busybox boot_patch.sh util_functions.sh; do
    [ -f "$TOOLS/$f" ] || { echo "缺少工具: $TOOLS/$f"; exit 1; }
done
echo "工具齐全（含 magisk64）"

echo "== 修补 boot =="
cd "$TOOLS"
# 每次从干净状态开始，清掉上次 unpack 残留
rm -rf ramdisk.cpio ramdisk.cpio.orig kernel dtb config new-boot.img 2>/dev/null || true
KEEPVERITY=false KEEPFORCEENCRYPT=false sh ./boot_patch.sh "$BOOTIMAGE"

[ -f new-boot.img ] || { echo "修补失败：没有生成 new-boot.img"; exit 1; }
cp new-boot.img "$OUT"
echo "== 完成 =="
echo "输出: $OUT"
echo "刷入: fastboot flash boot \"$OUT\" && fastboot reboot"
echo "验证: adb shell su -V   （返回 25200 即成功）"
