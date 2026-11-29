#!/usr/bin/env bash
#
# flash-part.sh —— 刷指定分区 + 校验 + 失败自动回退
#
# 用法：
#   ./scripts/flash-part.sh boot     out/boot-new.img       [--expect 4.14.357]
#   ./scripts/flash-part.sh recovery out/recovery-test.img
#
# 为什么提供 recovery 通道：
#   boot 分区是唯一启动路径，刷坏就整机黑屏，必须长按电源 15 秒再手动进
#   fastboot。recovery 分区独立，刷坏也不影响正常开机（不按音量上就不进
#   recovery），适合当「内核能不能起来」的试验田。
#
# 为什么必须 flash 不能 boot：
#   实测本机 `fastboot boot` 是空操作 —— 返回 OKAY 但实际仍从原分区启动。
#   用「原厂内核 + Magisk ramdisk」镜像验证过：无 Magisk 痕迹、内核版本不变。
set -uo pipefail

PART="${1:?用法: flash-part.sh <boot|recovery> <img> [--expect 子串]}"
IMG="${2:?}"
EXPECT=""
[ "${3:-}" = "--expect" ] && EXPECT="${4:-}"

cd "$(dirname "$0")/.."

case "$PART" in
  boot)     STOCK="firmware/boot.img" ;;
  recovery) STOCK="firmware/crux_images_V12.0.5.0.QFXCNXM_20201124.0000.00_10.0_cn/images/recovery.img" ;;
  *) echo "错误：分区只能是 boot 或 recovery" >&2; exit 1 ;;
esac

[ -f "$IMG" ]   || { echo "错误：找不到 $IMG" >&2; exit 1; }
[ -f "$STOCK" ] || { echo "错误：找不到回退包 $STOCK" >&2; exit 1; }

echo "分区: $PART"
echo "待刷: $IMG ($(stat -f%z "$IMG") B)"
echo "回退: $STOCK ($(md5 -q "$STOCK"))"

VER_DEV=$(adb shell getprop ro.build.version.incremental 2>/dev/null | tr -d '\r')
case "$VER_DEV" in
  V12.0.5.0.QFXCNXM) echo "设备版本: $VER_DEV ✅ 与回退包一致" ;;
  "")                echo "设备版本: <不在 Android，跳过核对>" ;;
  *) echo "!! 设备版本 $VER_DEV 与回退包 V12.0.5.0.QFXCNXM 不一致，中止" >&2; exit 1 ;;
esac

adb devices 2>/dev/null | grep -q "device$" && { adb reboot bootloader; sleep 12; }
fastboot devices 2>/dev/null | grep -q fastboot || {
  echo "!! 设备不在 fastboot。长按电源 15 秒后，音量下+电源 进入 fastboot。" >&2; exit 1; }

echo
echo "== 刷入 $PART =="
fastboot flash "$PART" "$IMG" || { echo "!! flash 失败，未做更改" >&2; exit 1; }

if [ "$PART" = "recovery" ]; then
  echo "== 已刷 recovery。请手动：长按电源 15 秒关机 → 音量上+电源 =="
  echo "   能进 recovery 界面 = 内核正常；黑屏 = 内核有问题，正常开机不受影响。"
  echo "   恢复原厂 recovery：fastboot flash recovery $(pwd)/$STOCK"
  exit 0
fi

echo "== 重启 =="
fastboot reboot

mkdir -p logs
PROBE="logs/probe-$(date +%H%M%S).log"
: > "$PROBE"
echo "探测日志: $PROBE"

echo
echo "== 等待启动（最多 180s）=="
BOOTED=0
for i in $(seq 1 36); do
  sleep 5
  RAW=$(adb devices 2>/dev/null | tail -n +2 | tr -d '\r' | awk 'NF')
  # 记录 offline / unauthorized 也算线索（说明 adbd 起来了但没通过授权）
  if echo "$RAW" | grep -q "device$"; then BOOTED=1; break; fi
  if [ $((i % 3)) -eq 0 ]; then
    printf '[%3ds] adb=%-30s fastboot=%s\n' "$((i*5))" "${RAW:-none}" \
      "$(fastboot devices 2>/dev/null | awk 'NF' | tr -d '\r' | head -1)" | tee -a "$PROBE"
  fi
  # 60s 时重启一次 adb server：host 侧 usb 状态卡住会误判成设备没起来
  [ "$i" -eq 12 ] && { adb kill-server >/dev/null 2>&1; adb start-server >/dev/null 2>&1; }
done

# adb 通了不等于系统起来了：Android 10 上「半启动」（adbd 起来、boot_completed
# 迟迟不置 1）恰恰是最有价值的状态，此时能直接抓到内核与 init 日志。
if [ "$BOOTED" -eq 1 ]; then
  echo "== adb 已连接，确认系统是否真的起来 =="
  DONE=0
  for i in $(seq 1 12); do
    [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && { DONE=1; break; }
    sleep 5
  done
  if [ "$DONE" -eq 0 ]; then
    echo "!! adb 通了但 sys.boot_completed != 1 —— 半启动，抓诊断"
    {
      echo "############ 半启动诊断 $(date) ############"
      echo "### getprop"
      adb shell getprop 2>&1
      echo "### /proc/uptime"; adb shell cat /proc/uptime 2>&1
      echo "### ps -A";       adb shell ps -A 2>&1
      echo "### mount";       adb shell mount 2>&1
      echo "### init.svc";    adb shell 'getprop | grep init.svc' 2>&1
      echo "### dmesg (末尾 400 行)"; adb shell dmesg 2>&1 | tail -400
      echo "### pstore";      adb shell 'ls -l /sys/fs/pstore' 2>&1
      echo "### last_kmsg";   adb shell cat /proc/last_kmsg 2>&1 | tail -200
    } >> "$PROBE" 2>&1
    echo "   诊断已保存: $PROBE"
    BOOTED=0
  fi
fi

if [ "$BOOTED" -eq 0 ]; then
  echo
  echo "################ 启动失败，尝试自动回退 ################"
  for i in $(seq 1 20); do
    if fastboot devices 2>/dev/null | grep -q fastboot; then
      fastboot flash boot "$STOCK" && fastboot reboot && echo "已回退，设备应能正常启动"
      exit 3
    fi
    sleep 5
  done
  echo "!! 设备未枚举，无法自动回退。人工：长按电源 15 秒 → 音量下+电源 → 执行"
  echo "   fastboot flash boot $(pwd)/$STOCK && fastboot reboot"
  exit 4
fi

echo
echo "== 启动成功 =="
adb shell '
echo "内核: $(cat /proc/version)"
echo "命名空间: $(ls /proc/self/ns/ | tr "\n" " ")"
echo "Magisk: $(ls /data/adb 2>/dev/null || echo 无)"
' 2>&1

if [ -n "$EXPECT" ]; then
  KV=$(adb shell cat /proc/version 2>/dev/null)
  case "$KV" in
    *"$EXPECT"*) echo "✅ 内核版本含 '$EXPECT'" ;;
    *) echo "!! 内核版本不含 '$EXPECT'，可能没刷进去：$KV" ;;
  esac
fi
