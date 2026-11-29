#!/bin/busybox sh
# ---------------------------------------------------------------------------
# crux 调试用 first-stage init
#
# 目的：内核本身在 recovery（有 ramdisk）下能跑，但 boot（ramdisk_size=0、
#       legacy SAR）下卡 logo 且 adb 不上线。这个 ramdisk 用来把「内核到底
#       收到了什么 cmdline / 能不能挂上 system 分区」记录下来，写到 system
#       分区根目录的 crux-dbg.log，Android 起来后 adb cat 就能看。
#
# 记录完还会尝试 switch_root 进 Android 的 init —— 成功的话手机直接开机，
# 等于顺手验证「mount system + switch_root」这条路可行（Magisk 就是这么干的）。
# ---------------------------------------------------------------------------
BB=/bin/busybox
export PATH=/bin

$BB mkdir -p /proc /sys /dev /tmp /mnt
$BB mount -t proc proc /proc
$BB mount -t sysfs sysfs /sys
$BB mount -t devtmpfs devtmpfs /dev
$BB mkdir -p /dev/pts
$BB mount -t devpts devpts /dev/pts

LOG=/tmp/dbg.log

{
  echo "========== crux dbg-ramdisk =========="
  echo "--- /proc/cmdline ---"
  $BB cat /proc/cmdline 2>&1
  echo
  echo "--- /sys/.../chosen/bootargs ---"
  $BB cat /sys/firmware/devicetree/base/chosen/bootargs 2>&1
  echo
  echo "--- /dev 里的块设备 ---"
  $BB ls -l /dev | $BB grep -E "sd[a-z]|mmcblk|by-name" 2>&1 | $BB head -60
  echo "--- /proc/partitions ---"
  $BB cat /proc/partitions 2>&1
} > $LOG 2>&1

# ---- 找 system 分区：优先 sda33（by-name 映射实测），失败再扫邻近分区 ----
SYS=""
for d in /dev/sda33 /dev/sda30 /dev/sda31 /dev/sda32; do
  [ -b "$d" ] || continue
  if $BB mount -t ext4 -o rw "$d" /mnt 2>>$LOG; then
    if [ -e /mnt/system/bin/init ] || [ -e /mnt/init ]; then
      SYS="$d"
      break
    fi
    echo "  [$d] 能挂载但没有 init，跳过" >> $LOG
    $BB umount /mnt
  fi
done

{
  echo "--- system 分区: ${SYS:-NOT FOUND} ---"
  echo "--- dmesg（尾部 20KB）---"
  $BB dmesg 2>&1 | $BB tail -c 20000
  echo
  echo "--- /sys/fs/pstore（上一次启动留下的 panic / console 记录）---"
  $BB ls -l /sys/fs/pstore 2>&1
  for f in /sys/fs/pstore/*; do
    [ -f "$f" ] || continue
    echo "### $f"
    $BB cat "$f" 2>&1
    echo "### /$f 结束"
  done
} >> $LOG 2>&1

if [ -z "$SYS" ]; then
  echo "FATAL: 没找到 system 分区，无法继续" >> $LOG
  # 没有可用输出通道，就地挂住（避免 panic 重启刷掉 ramoops）
  while true; do $BB sleep 3600; done
fi

# ---- 落盘（Android 起来后可直接 adb cat /crux-dbg.log）----
$BB cp $LOG /mnt/crux-dbg.log
$BB chmod 0644 /mnt/crux-dbg.log
$BB sync

# ---- 尝试 switch_root 进 Android ----
# 不 move 挂载点：Android 的 first-stage init 自己会 mount /dev /proc /sys，
# 把旧的先卸掉，busybox switch_root 才能干净删掉旧 root。
$BB umount /dev/pts 2>/dev/null
$BB umount /dev 2>/dev/null
$BB umount /sys 2>/dev/null
$BB umount /proc 2>/dev/null
exec $BB switch_root /mnt /system/bin/init

# switch_root 失败才会到这里
while true; do $BB sleep 3600; done
