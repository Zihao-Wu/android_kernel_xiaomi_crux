#!/bin/busybox sh
# ---------------------------------------------------------------------------
# crux 取证 init
#
# 目标：作为 first-stage init 运行（root 权限），把「内核态」信息写到
#       /cache 分区，然后强制重启回正常 Android —— 不留死机状态。
#
# 为什么要 mknod：原厂 config 是 # CONFIG_DEVTMPFS is not set，
#   /dev 是空的，必须自己建设备节点才能访问块设备。
# ---------------------------------------------------------------------------
BB=/bin/busybox
export PATH=/bin

$BB mkdir -p /proc /sys /dev /tmp /mnt /dev/pts 2>/dev/null
$BB mount -t proc proc /proc 2>/dev/null
$BB mount -t sysfs sysfs /sys 2>/dev/null
$BB mount -t devtmpfs devtmpfs /dev 2>/dev/null

# 基础节点（devtmpfs 不可用时手动创建）
[ -c /dev/null ]    || $BB mknod -m 666 /dev/null c 1 3    2>/dev/null
[ -c /dev/zero ]    || $BB mknod -m 666 /dev/zero c 1 5    2>/dev/null
[ -c /dev/console ] || $BB mknod -m 600 /dev/console c 5 1 2>/dev/null

# cache 分区：/dev/block/sda29（挂载表实测），sd 主设备号 8
[ -b /dev/sda29 ] || $BB mknod -m 600 /dev/sda29 b 8 29 2>/dev/null

LOG=/mnt/crux-dbg.log
GOT=0

for d in /dev/sda29 /dev/block/sda29; do
  if $BB mount -t ext4 -o rw "$d" /mnt 2>/dev/null; then
    GOT=1
    break
  fi
done

if [ "$GOT" = "1" ]; then
  {
    echo "================ crux 取证 ramdisk ================"
    echo "--- /proc/version ---"
    $BB cat /proc/version 2>&1
    echo
    echo "--- /proc/cmdline ---"
    $BB cat /proc/cmdline 2>&1
    echo
    echo "--- chosen/bootargs ---"
    $BB cat /sys/firmware/devicetree/base/chosen/bootargs 2>&1
    echo
    echo "--- device-tree model ---"
    $BB cat /sys/firmware/devicetree/base/model 2>&1
    echo
    echo "--- /proc/partitions ---"
    $BB cat /proc/partitions 2>&1
    echo
    echo "--- pstore 目录 ---"
    $BB ls -la /sys/fs/pstore/ 2>&1
    for f in /sys/fs/pstore/*; do
      [ -f "$f" ] || continue
      echo "### $f"
      $BB cat "$f" 2>&1
      echo
    done
    echo
    echo "--- dmesg 全文 ---"
    $BB dmesg 2>&1
    echo
    echo "================ 结束 ================"
  } > "$LOG" 2>&1
  $BB sync
  # 让 adb shell（uid 2000）能读到：cache 挂载点本身是 770 root:cache，
  # shell 进不去，所以把目录和文件都放开。cache 分区本来就可清，无风险。
  $BB chmod 755 /mnt 2>/dev/null
  $BB chmod 644 "$LOG" 2>/dev/null
  $BB sync
  $BB umount /mnt 2>/dev/null
fi

$BB sync
# 延时再重启：给日志落盘时间，同时让「是否执行过 ramdisk」有可观测的时间差
$BB sleep 10
$BB reboot -f 2>/dev/null
# 兜底：reboot 失败也不能停在这里
while true; do $BB sleep 1; done
