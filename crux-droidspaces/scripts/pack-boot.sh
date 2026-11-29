#!/usr/bin/env bash
#
# pack-boot.sh —— 把 out/Image.gz 打包成可刷入的内核镜像。【草案 / 半自动】
#
# 本脚本**不会**自动刷机、不会自动下载、不会动 boot 分区。
# 它做三件事：
#   1) 检查构建产物与环境；
#   2) 生成"路径 A：AnyKernel3 zip"（推荐，低风险，不动 ramdisk）；
#   3) 生成"路径 B：重打包 boot.img"的具体命令清单（需人工确认参数后执行）。
#
# 用法：
#   ./scripts/pack-boot.sh a        # 打 AnyKernel3 zip
#   ./scripts/pack-boot.sh b        # 打印 boot.img 重打包步骤（不执行 mkbootimg）
#   ./scripts/pack-boot.sh check    # 只做产物/工具检查
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORKDIR=$(cd "$SCRIPT_DIR/.." && pwd)
OUT="$WORKDIR/out"
IMG="$OUT/Image.gz"
WORK="$WORKDIR/work"

MODE="${1:-check}"

# ---------------------------------------------------------------- 0. 前置检查
echo "== 0. 检查 =="
if [ ! -f "$IMG" ]; then
  echo "!! 缺少 ${IMG}，先跑 ./scripts/build-kernel.sh" >&2
  exit 1
fi
echo "产物 : $IMG ($(wc -c < "$IMG" | tr -d ' ') bytes)"
echo "sha256: $( (shasum -a 256 "$IMG" 2>/dev/null || sha256sum "$IMG") | cut -d' ' -f1)"

if command -v zip >/dev/null 2>&1; then
  echo "zip   : $(command -v zip)"
else
  echo "zip   : 未安装（路径 A 需要；macOS 自带 /usr/bin/zip）"
fi

if command -v mkbootimg >/dev/null 2>&1; then
  echo "mkbootimg: $(command -v mkbootimg)"
else
  echo "mkbootimg: 未安装（路径 B 需要：pip3 install --user mkbootimg）"
fi

# ---------------------------------------------------------------- 路径 A
# AnyKernel3：一个"通用刷机包"，由 TWRP/Magisk 执行。
# 它的做法是：拆开设备上现有的 boot.img → 把 kernel 换成包里的 Image.gz →
# 原样打回去。**ramdisk 完全不动**，所以：
#   - 已有的 Magisk 修补、fstab、cmdline 全部保留；
#   - 不需要知道 base/offset/pagesize 等参数（AK3 从设备读取）；
#   - 出问题刷回原厂 boot.img 即可。
if [ "$MODE" = "a" ]; then
  AK3_DIR="${AK3_DIR:-$WORKDIR/anykernel3}"

  echo
  echo "== A. 构建 AnyKernel3 zip =="
  if [ ! -f "$AK3_DIR/anykernel.sh" ]; then
    cat >&2 <<EOF
!! 缺少 AnyKernel3 模板。请先准备：
   git clone --depth=1 https://github.com/osm0sis/AnyKernel3 "$AK3_DIR"
   # 或下载 zip 解压到 $AK3_DIR
   可选：删除 $AK3_DIR 下其他设备的 patch/ 与 ramdisk/ 子目录，只留通用文件
EOF
    exit 1
  fi

  # TODO(人工)：打开 $AK3_DIR/anykernel.sh 至少确认以下三项
  #   do.devicecheck=1
  #   device.name1=crux           # 用 `adb shell getprop ro.product.device` 确认（crux）
  #   block=/dev/block/bootdevice/by-name/boot;   # 用 `adb shell ls -l` 确认设备上真实路径
  #   kernel.string=Crux 4.14 + Droidspaces
  #   is_slot_device=0            # crux 是 A-only 机型，没有 A/B 槽位
  echo "TODO: 确认 $AK3_DIR/anykernel.sh 里的 device.name1 / block / is_slot_device"

  cp -f "$IMG" "$AK3_DIR/Image.gz"
  # TODO(人工)：如果本内核需要额外 dtb，可把 out/arch/arm64/boot/dts/... 下的 dtb 放进 $AK3_DIR/dtb/
  #            crux 的 dtb 由 boot.img 内 dtb 分区或 qcdt 携带，一般**不需要**动，先不加。

  ZIP="$OUT/AnyKernel3-crux-droidspaces-$(date +%m%d-%H%M).zip"
  ( cd "$AK3_DIR" && rm -f "$ZIP" && zip -r9 "$ZIP" . -x '*.git*' 'README*' '*.placeholder' )
  echo "OK: $ZIP"
  echo
  echo "刷入（二选一）："
  echo "  TWRP : adb push \"$ZIP\" /sdcard/ && 在 TWRP 里 Install 选它"
  echo "  Magisk: 打开 Magisk App → 模块 → 从本地安装 → 选该 zip（需已 root）"
  exit 0
fi

# ---------------------------------------------------------------- 路径 B
# 重打包 boot.img：拿原厂 boot.img，只替换 kernel，ramdisk/cmdline/header 参数原样复制。
# 风险高于路径 A（参数抄错会直接砖），但产物是标准 boot.img，可用 fastboot 直接刷/临时引导。
if [ "$MODE" = "b" ]; then
  mkdir -p "$WORK/boot"
  cat <<EOF

== B. 重打包 boot.img（命令清单，需人工逐条确认后执行）==

B1) 从线刷包取出原厂 boot.img（如果还没解）
    mkdir -p "$WORK/stock"
    tar -xzf "$WORKDIR/firmware/crux_stock_V12.0.5.0.tgz" -C "$WORK/stock" images/boot.img
    # TODO(人工)：确认解出来的确实是 crux / V12.0.5.0 的 boot.img（tar -tzf 先看一眼）

B2) 解包（AOSP python 工具，单文件即可，无需 Android SDK）
    # 若 pip 已装 mkbootimg 包：
    unpack_bootimg --boot_img "$WORK/stock/images/boot.img" \\
                   --out "$WORK/boot/unpacked" --format mkbootimg
    # 若上面命令不存在，从 AOSP 取单文件脚本（仅依赖 python3）：
    #   curl -sL "https://android.googlesource.com/platform/system/tools/mkbootimg/+/refs/heads/main/unpack_bootimg.py?format=TEXT" | base64 -d > /tmp/unpack_bootimg.py
    #   python3 /tmp/unpack_bootimg.py --boot_img ... --out ... --format mkbootimg
    # TODO(人工)：确认工具可用后再继续

B3) 核对关键点（**这一步不能跳**）
    file "$WORK/boot/unpacked/kernel"      # 必须是 gzip compressed data（Android 10 crux 的 boot 里放的是 Image.gz）
    # 若显示 "Linux kernel ARM64 boot executable Image"（未压缩），
    # 则本次要打包的应是 out/arch/arm64/boot/Image 而不是 Image.gz —— 需回头改 B4 的 --kernel。
    cat "$WORK/boot/unpacked/kernel_cmdline"   # 记下 cmdline，重打包时原样传回
    ls -l "$WORK/boot/unpacked/"               # 应看到 kernel / ramdisk / second（可能为空）

B4) 重打包（参数**全部照抄 B2 输出里 mkbootimg 那一行**，不要手写猜）
    mkbootimg \\
      --kernel "$IMG" \\
      --ramdisk "$WORK/boot/unpacked/ramdisk" \\
      --cmdline "\$(cat "$WORK/boot/unpacked/kernel_cmdline")" \\
      --base 0x00000000 --kernel_offset 0x00008000 \\
      --ramdisk_offset 0x01000000 --tags_offset 0x00000100 \\
      --pagesize 4096 --header_version 0 \\
      --os_version 10.0.0 --os_patch_level 2020-11 \\
      -o "$OUT/boot-crux-droidspaces.img"
    # TODO(人工)：上面 base/offset/pagesize/header_version/os_* 是 SM8150 Android 10 的常见值，
    #            **必须**用 B2 打印出的实际值覆盖；header_version 错会导致 fastboot 拒绝或无法启动。

B5) 自检（在刷之前）
    ls -lh "$OUT/boot-crux-droidspaces.img"
    # 与你原厂 boot.img 体量应接近（差几 MB 以内）；差一个数量级说明参数错了
    # 可选：再次 unpack 自己打出来的镜像，确认 kernel 段 sha256 与 $IMG 一致

EOF
  exit 0
fi

# ---------------------------------------------------------------- 通用：刷机与回退
cat <<EOF

== 两种路径通用的"试引导 → 落盘"流程 ==

前提（人工确认）：
  - 解锁 bootloader（fastboot oem device-info 看 unlocked: true），未解锁无法 fastboot boot/flash；
  - 已备份原厂 boot.img：$WORK/stock/images/boot.img（路径 A 刷回用它，路径 B 也用它）；
  - adb/fastboot 可用（platform-tools），USB 调试已开。

步骤：
  1. adb reboot bootloader
  2. fastboot devices                     # 必须能看到设备
  3. fastboot boot <你的镜像>              # ★ 只临时引导，不写 flash，重启即恢复原状
       - 路径 A 产出的 zip 不能 fastboot boot，需先按 B 打出 boot.img 才能试引导；
       - 若报 "FAILED (remote: 'unknown command')" 或直接黑屏回到 bootloader，
         说明 bootloader 不允许临时引导，只能走"先刷再验"（风险升高，建议先确认回退包可用）。
  4. 等 1~2 分钟看是否正常进系统，然后核验：
       adb shell uname -a                # 版本号应含你编译时的 localversion / 日期
       adb shell ls /proc/self/ns        # 应看到 ipc mnt net pid user uts —— 命名空间生效
       adb shell 'zcat /proc/config.gz 2>/dev/null | grep -E "CONFIG_(PID_NS|IPC_NS|OVERLAY_FS)="' \\
         || echo "无 /proc/config.gz（未开 IKCONFIG_PROC），跳过；以 /proc/self/ns 为准"
       adb shell dmesg | grep -iE "panic|Oops" | head   # 不应有新的 panic
  5. 确认稳定后落盘：
       adb reboot bootloader
       fastboot flash boot <你的 boot.img>   # 路径 A 则在 TWRP/Magisk 里刷 zip
       fastboot reboot
  6. 装 Droidspaces App → 建容器 → 起一个 Debian 12 rootfs 验证。

回退（任何一步不对劲就执行）：
  fastboot flash boot $WORK/stock/images/boot.img && fastboot reboot
  # 注意：如果之前用 Magisk 打过补丁，回退到"原厂 boot"会丢 root；
  #       想保 root 就回退到你自己备份的 Magisk 版 boot.img。

已知风险点（人工判断，不要盲刷）：
  - Android 10 有 AVB/verity：改过的 boot 在部分机型上会导致 dm-verity 校验失败而无法开机。
    此时通常需要 \`fastboot --disable-verity --disable-verification flash vbmeta ...\`，
    请先确认有完整线刷包能救砖再考虑。
  - 内核 cmdline 里的 androidboot.selinux / console 参数不要改。
  - 不要顺手 flash dtbo / vbmeta / system，本流程只碰 boot 分区。
EOF
