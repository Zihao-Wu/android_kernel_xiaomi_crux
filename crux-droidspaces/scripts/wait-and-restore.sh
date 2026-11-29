#!/usr/bin/env bash
# wait-and-restore.sh — 守候 fastboot 出现，自动刷回原厂 boot，并读取调试日志
set -uo pipefail
cd "$(dirname "$0")/.."

TIMEOUT_S="${TIMEOUT_S:-2400}"
echo "== 等待 fastboot（最多 ${TIMEOUT_S}s）=="
FOUND=0
N=$(( TIMEOUT_S / 2 ))
for i in $(seq 1 $N); do
  if fastboot devices 2>/dev/null | grep -q .; then FOUND=1; break; fi
  if [ $((i % 15)) -eq 0 ]; then echo "  等待中 $((i*2))s..."; fi
  sleep 2
done
[ "$FOUND" = 1 ] || { echo "!! 超时：没等到 fastboot"; exit 1; }

echo "== fastboot 就绪 =="
fastboot devices
echo "== 刷回原厂 boot =="
fastboot flash boot firmware/boot.img || exit 1
fastboot reboot

echo "== 等待 Android =="
OK=0
for i in $(seq 1 40); do
  if adb devices 2>/dev/null | grep -q "device$"; then OK=1; break; fi
  sleep 5
done
[ "$OK" = 1 ] || { echo "!! Android 没起来"; exit 1; }

echo "== 内核 =="
adb shell uname -a
echo "== crux-dbg.log =="
adb shell "ls -l /crux-dbg.log 2>&1"
adb shell "cat /crux-dbg.log 2>&1" | head -120
