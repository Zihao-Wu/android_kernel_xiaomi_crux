#!/usr/bin/env bash
#
# recover.sh —— 把 boot 分区刷回原厂，解除手机启动循环
#
# 用法：
#   ./scripts/recover.sh
#
# 手机现在的状态：boot 分区里是一个不能正常启动的内核（缺 ext4 加密支持），
# 表现是黑屏/无限重启、USB 不枚举。
#
# 需要人工做一步：让手机进 fastboot
#   长按电源键 15 秒强制关机 → 然后 音量下 + 电源键 直到出现 FASTBOOT 字样
#
# 本脚本会等手机出现在 fastboot，然后自动刷回原厂 boot.img。
set -uo pipefail

cd "$(dirname "$0")/.."
STOCK="firmware/boot.img"

[ -f "$STOCK" ] || { echo "错误：找不到 $STOCK" >&2; exit 1; }

echo "回退镜像: $STOCK"
echo "          大小 $(stat -f%z "$STOCK") B"
echo "          md5  $(md5 -q "$STOCK")"
echo "          来源 V12.0.5.0.QFXCNXM 官方固件包（与设备版本一致）"
echo
echo "等待设备进入 fastboot ..."
echo "  请：长按电源键 15 秒强制关机，然后按住 音量下 + 电源键"
echo

N=0
while ! fastboot devices 2>/dev/null | grep -q fastboot; do
  N=$((N + 1))
  [ $((N % 10)) -eq 0 ] && echo "  ...仍在等待（已 $((N * 3))s）"
  sleep 3
done

echo
echo "检测到设备: $(fastboot devices | awk '{print $1}')"
echo "开始刷回原厂 boot ..."
fastboot flash boot "$STOCK" || { echo "!! 刷入失败" >&2; exit 1; }
fastboot reboot
echo
echo "完成。手机应能正常开机。"
echo "开机后如果还想继续折腾，直接告诉我。"
