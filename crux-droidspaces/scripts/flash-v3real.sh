#!/usr/bin/env bash
# flash-v3real.sh — 刷入 4.14.357 容器内核并验证，失败自动回退到 Android 11 原 boot
# 与 flash-part.sh 的区别：回退包是 Android 11 的 roots/boot-current-backup.img（带 Magisk），
# 不是 flash-part.sh 里那个 Android 10 的 firmware/boot.img（版本不兼容）。
set -uo pipefail
cd "$(dirname "$0")/.."

IMG="out/boot-v3real.img"
STOCK="<YOUR_PROJECT_DIR>/roots/boot-current-backup.img"
EXPECT="4.14.357"

[ -f "$IMG" ]   || { echo "找不到 $IMG" >&2; exit 1; }
[ -f "$STOCK" ] || { echo "找不到回退包 $STOCK" >&2; exit 1; }

echo "待刷: $IMG"
echo "回退: $STOCK ($(md5 -q "$STOCK"))"
echo "预期内核: $EXPECT"

# 进 fastboot
adb devices 2>/dev/null | grep -q "device$" && { echo "重启到 fastboot..."; adb reboot bootloader; sleep 12; }
fastboot devices 2>/dev/null | grep -q fastboot || {
  echo "!! 设备不在 fastboot。长按电源 15 秒 → 音量下+电源 进 fastboot 后重试。" >&2; exit 1; }

echo "== 刷入 boot =="
fastboot flash boot "$IMG" || { echo "flash 失败，未更改" >&2; exit 1; }
echo "== 重启 =="
fastboot reboot

mkdir -p logs
PROBE="logs/probe-v3real-$(date +%H%M%S).log"
: > "$PROBE"
echo "探测日志: $PROBE"

echo "== 等待启动（最多 180s）=="
BOOTED=0
for i in $(seq 1 36); do
  sleep 5
  RAW=$(adb devices 2>/dev/null | tail -n +2 | tr -d '\r' | awk 'NF')
  if echo "$RAW" | grep -q "device$"; then BOOTED=1; break; fi
  if [ $((i % 3)) -eq 0 ]; then
    printf '[%3ds] adb=%-24s fastboot=%s\n' "$((i*5))" "${RAW:-none}" \
      "$(fastboot devices 2>/dev/null | awk 'NF' | tr -d '\r' | head -1)" | tee -a "$PROBE"
  fi
  [ "$i" -eq 12 ] && { adb kill-server >/dev/null 2>&1; adb start-server >/dev/null 2>&1; }
done

if [ "$BOOTED" -eq 1 ]; then
  echo "== adb 已连接，确认内核版本 =="
  sleep 8
  KVER=$(adb shell uname -r 2>/dev/null | tr -d '\r')
  echo "   内核: $KVER"
  if echo "$KVER" | grep -q "$EXPECT"; then
    echo "✅ 启动成功，内核为 $KVER"
    echo "== 验证容器能力 =="
    adb shell "su -c 'unshare -pf sh -c \"echo PID_NS_OK\"; unshare -i sh -c \"echo IPC_NS_OK\"'" 2>&1 | tee -a "$PROBE"
    exit 0
  else
    echo "!! 内核不符（$KVER），可能未刷入或被系统回退"
  fi
fi

echo "################ 启动失败，自动回退 ################"
adb reboot bootloader >/dev/null 2>&1 || true
sleep 12
fastboot devices 2>/dev/null | grep -q fastboot || {
  echo "!! 无法进 fastboot。请长按电源 15 秒 → 音量下+电源，然后手动："
  echo "   fastboot flash boot $STOCK && fastboot reboot" >&2; exit 1; }
fastboot flash boot "$STOCK" 2>&1 | tail -3
fastboot reboot 2>&1 | tail -2
echo "已回退到 Android 11 原 boot（带 Magisk）"
