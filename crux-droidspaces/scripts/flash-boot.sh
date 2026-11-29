#!/usr/bin/env bash
#
# flash-boot.sh —— 刷 boot 分区 + 自动验证 + 失败自动回退
#
# 用法：
#   ./scripts/flash-boot.sh out/boot-B-kernelonly.img
#   ./scripts/flash-boot.sh out/boot-B-kernelonly.img --expect 4.14.357
#
# 为什么必须 flash 而不能 boot：
#   实测本机 `fastboot boot` 是空操作 —— 返回 OKAY 但实际仍从 boot 分区启动。
#   用「原厂内核 + Magisk ramdisk」的镜像验证过：没有 Magisk 痕迹、内核版本不变。
#   所以只能写分区。
#
# 安全检查：
#   1. 刷前确认设备版本与回退包版本一致
#   2. 刷后 90 秒内没起来 → 自动尝试刷回原厂
#   3. 若设备已无法枚举（内核死），只能人工 音量下+电源 进 fastboot
set -uo pipefail

IMG="${1:?用法: flash-boot.sh <boot.img> [--expect <子串>]}"
EXPECT=""
[ "${2:-}" = "--expect" ] && EXPECT="${3:-}"

cd "$(dirname "$0")/.."
STOCK="firmware/boot.img"

[ -f "$IMG" ] || { echo "错误：找不到 $IMG" >&2; exit 1; }
[ -f "$STOCK" ] || { echo "错误：找不到回退包 $STOCK" >&2; exit 1; }

echo "待刷: $IMG ($(stat -f%z "$IMG") B)"
echo "回退: $STOCK ($(stat -f%z "$STOCK") B, md5 $(md5 -q "$STOCK"))"

# ---------------------------------------------------------------- 版本核对
VER_DEV=$(adb shell getprop ro.build.version.incremental 2>/dev/null | tr -d '\r')
echo "设备版本: ${VER_DEV:-<不在 adb>}"
case "$VER_DEV" in
  V12.0.5.0.QFXCNXM) echo "  ✅ 与回退包版本一致" ;;
  "") echo "  (设备不在 Android，跳过版本核对)" ;;
  *) echo "  !! 设备版本与回退包(${VER_DEV} vs V12.0.5.0.QFXCNXM) 不一致，中止"; exit 1 ;;
esac

# ---------------------------------------------------------------- 进 fastboot
adb devices 2>/dev/null | grep -q "device$" && { adb reboot bootloader; sleep 12; }
fastboot devices 2>/dev/null | grep -q fastboot || {
  echo "!! 设备不在 fastboot。请长按电源 15 秒后，音量下+电源 进入 fastboot。" >&2; exit 1; }

echo
echo "== 刷入 =="
fastboot flash boot "$IMG" || { echo "!! flash 失败，未做任何更改" >&2; exit 1; }
echo "== 重启 =="
fastboot reboot

# ---------------------------------------------------------------- 验证
echo
echo "== 等待启动（最多 150s）=="
BOOTED=0
for i in $(seq 1 30); do
  sleep 5
  if adb devices 2>/dev/null | grep -q "device$"; then BOOTED=1; break; fi
  printf '  %ds...\n' "$((i*5))"
done

if [ "$BOOTED" -eq 0 ]; then
  echo
  echo "################ 启动失败，尝试自动回退 ################"
  for i in $(seq 1 20); do
    if fastboot devices 2>/dev/null | grep -q fastboot; then
      echo "设备在 fastboot，刷回原厂..."
      fastboot flash boot "$STOCK" && fastboot reboot && echo "已回退，设备应能正常启动"
      exit 3
    fi
    sleep 5
  done
  echo "!! 设备未枚举，无法自动回退。"
  echo "   请人工操作：长按电源 15 秒 → 音量下+电源 进 fastboot → 执行"
  echo "     fastboot flash boot $(pwd)/$STOCK"
  exit 4
fi

echo
echo "== 启动成功 =="
adb shell '
echo "内核: $(cat /proc/version)"
echo "命名空间:"; ls /proc/self/ns/
echo "Magisk:"; ls /data/adb 2>/dev/null || echo "  /data/adb 不存在"
' 2>&1

if [ -n "$EXPECT" ]; then
  KV=$(adb shell cat /proc/version 2>/dev/null)
  case "$KV" in
    *"$EXPECT"*) echo "✅ 内核版本包含预期子串 '$EXPECT'" ;;
    *) echo "!! 内核版本不含 '$EXPECT'，可能没刷进去：$KV" ;;
  esac
fi
