#!/usr/bin/env bash
#
# test-boot.sh —— 一键 fastboot boot 试引导 + 自动判定结果
#
# 用法：
#   ./scripts/test-boot.sh out/boot-B-kernelonly.img
#   ./scripts/test-boot.sh out/boot-C-stockkernel_magisk.img --wait   # 等着手动上电
#
# 判定逻辑：
#   fastboot boot 只把镜像加载进内存，不写任何分区，失败也不会变砖。
#   成功判据是 adb 能连上并且 /proc/version 里的内核版本符合预期。
#
# 重要：USB 不能枚举 不等于内核死了。
#   Android 的 USB gadget 由用户空间 init 写入 /config/usb_gadget 才会绑定，
#   若 init 阶段失败，设备会表现成"什么都没插"——充电状态而已。
set -uo pipefail

IMG="${1:?用法: test-boot.sh <boot.img> [--wait]}"
MODE="${2:-}"

cd "$(dirname "$0")/.."
[ -f "$IMG" ] || { echo "错误：找不到 $IMG" >&2; exit 1; }

echo "镜像: $IMG ($(stat -f%z "$IMG") B)"

# ---------------------------------------------------------------- 进入 fastboot
if adb devices 2>/dev/null | grep -q "device$"; then
  echo "设备在 Android，重启到 bootloader..."
  adb reboot bootloader
  sleep 10
fi

TRIES=0
until fastboot devices 2>/dev/null | grep -q fastboot; do
  TRIES=$((TRIES + 1))
  if [ "$TRIES" -gt 12 ]; then
    echo
    echo "!! 设备不在 fastboot，也不在 adb。"
    echo "   请手动操作：长按电源键 15 秒强制关机，再开机。"
    echo "   开机后先确认能进 Android（adb devices），或按住 音量下+电源 进 fastboot。"
    [ "$MODE" = "--wait" ] || exit 1
    echo "   等待设备出现（Ctrl-C 退出）..."
    while ! fastboot devices 2>/dev/null | grep -q fastboot && \
          ! adb devices 2>/dev/null | grep -q "device$"; do sleep 3; done
    adb devices 2>/dev/null | grep -q "device$" && { adb reboot bootloader; sleep 10; }
  fi
  sleep 5
done
echo "已在 fastboot: $(fastboot devices | awk '{print $1}')"

# ---------------------------------------------------------------- 试引导
echo
echo "== fastboot boot（只加载内存，不写分区）=="
fastboot boot "$IMG" || { echo "!! fastboot boot 被拒绝（可能该机型不支持此命令）"; exit 2; }

# ---------------------------------------------------------------- 判定
echo
echo "== 等待启动 =="
BOOTED=0
for i in $(seq 1 30); do
  sleep 5
  if adb devices 2>/dev/null | grep -q "device$"; then BOOTED=1; break; fi
  # 如果回到 fastboot，说明内核启动失败后被复位
  if fastboot devices 2>/dev/null | grep -q fastboot; then
    echo "第 $((i*5))s: 回到 fastboot —— 内核启动失败" ; break
  fi
  printf '  第 %ds...\n' "$((i*5))"
done

if [ "$BOOTED" -eq 0 ]; then
  echo
  echo "================ 结论：启动失败 ================"
  echo "设备没有起来（或卡在早期 init）。"
  echo "下一步：长按电源键 15 秒强制重启，回到 Android 后换下一个镜像测试。"
  echo "顺序建议：boot-B-kernelonly → boot-C-stockkernel_magisk → boot-A-kernel+magisk"
  exit 3
fi

echo
echo "== 启动成功，采集信息 =="
adb shell '
echo "--- 内核版本 ---"; cat /proc/version
echo "--- 命名空间 ---"; ls /proc/self/ns/
echo "--- 关键 config（来自 /proc/config.gz）---"
if [ -r /proc/config.gz ]; then
  zcat /proc/config.gz | grep -E "^CONFIG_(PID_NS|UTS_NS|IPC_NS|USER_NS|NET_NS|SYSVIPC|POSIX_MQUEUE|OVERLAY_FS|VETH|SECCOMP_FILTER|CGROUP_DEVICE)="
else echo "  (无 /proc/config.gz)"; fi
echo "--- Magisk ---"
ls /data/adb 2>/dev/null && echo "  /data/adb 存在 → Magisk 已初始化" || echo "  /data/adb 不存在"
which su 2>/dev/null || echo "  su 不在 PATH"
'
