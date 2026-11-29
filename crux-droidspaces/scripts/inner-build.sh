#!/usr/bin/env bash
# inner-build.sh —— 在容器内执行的内核构建脚本（由 build-kernel.sh 调用）
#
# 入参：SRC_C / OUT_C / DEFCONFIG_P / JOBS_P / KZIP_C / NO_FEATURES_P
#
# 工具链：clang + ld.lld（依据树内 build.config.common）
# 配置基线：/work/scripts/base-stock.config（真实原厂 .config）
#           而不是 arch/arm64/configs/crux_stock_defconfig
set -euo pipefail
export LC_ALL=C

: "${SRC_C:?}" "${OUT_C:?}" "${KZIP_C:?}"

# ---------------------------------------------------------------- 源码准备
if [ ! -d "$SRC_C" ]; then
  echo "== [0/6] 解包源码到 $SRC_C =="
  mkdir -p /src
  cd /src
  unzip -q "$KZIP_C"
  echo "解包完成: $(ls -d /src/android_kernel_xiaomi_crux-* 2>/dev/null | head -1)"
fi

cd "$SRC_C"

# 兼容垫片：4.14 部分分支直接用 #if __has_attribute(...)，在 vdso32 的预处理环境下
# 该运算符未定义，会报 "missing binary operator before token ("。
python3 /work/scripts/apply-shim.py "$SRC_C"

JOBS="${JOBS_P:-$(nproc)}"

# 树内 build.config.common 指定的组合：CC=clang / LD=ld.lld，binutils 走 GNU。
# --target=aarch64-linux-gnu 由 Makefile 依据 CROSS_COMPILE 自动补（CLANG_FLAGS）。
MAKE_BASE="make ARCH=arm64 O=$OUT_C \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf-"

echo "== [1/6] 工具链检查 =="
clang --version  2>&1 | head -2
ld.lld --version 2>&1 | head -1
aarch64-linux-gnu-ld --version 2>&1 | head -1 || true
make --version | head -1
echo "并行度 -j$JOBS"

echo
echo "== [2/6] 生成配置（基线：真实原厂 .config）=="
mkdir -p "$OUT_C"
rm -f "$OUT_C/.config"

BASE=/work/scripts/base-stock.config
if [ -f "$BASE" ]; then
  cp -f "$BASE" "$OUT_C/.config"
  echo "基线 $BASE: $(grep -cE '^CONFIG_' "$OUT_C/.config") 个 CONFIG 行"
else
  echo "!! 找不到 $BASE，回退到 $DEFCONFIG_P"
  $MAKE_BASE "$DEFCONFIG_P" > /tmp/defconfig.log 2>&1 || { tail -20 /tmp/defconfig.log; exit 1; }
fi

# CAF 的 CPU 拓扑掩码如果没有值，kconfig 会判 invalid 并中断
sed -i \
  -e 's/^CONFIG_LITTLE_CPU_MASK=$/CONFIG_LITTLE_CPU_MASK=15/' \
  -e 's/^CONFIG_BIG_CPU_MASK=$/CONFIG_BIG_CPU_MASK=112/' \
  -e 's/^CONFIG_PRIME_CPU_MASK=$/CONFIG_PRIME_CPU_MASK=128/' \
  "$OUT_C/.config"

# 两段注入：
#   fixup.config       —— 为了让内核真能起来而做的修正 + 树缺陷规避
#   droidspaces.config —— 容器运行需要的功能（NO_FEATURES=1 时跳过，便于二分）
if [ -f /work/scripts/fixup.config ]; then
  cat /work/scripts/fixup.config >> "$OUT_C/.config"
  echo "注入 fixup.config"
fi

if [ "${NO_FEATURES_P:-0}" = "1" ]; then
  echo "  NO_FEATURES=1：不注入 droidspaces.config（只验证内核能否开机）"
elif [ -f /work/scripts/droidspaces.config ]; then
  cat /work/scripts/droidspaces.config >> "$OUT_C/.config"
  echo "注入 droidspaces.config"
else
  echo "  !! 未找到 droidspaces.config，跳过注入"
fi

$MAKE_BASE olddefconfig > /tmp/olddefconfig.log 2>&1 || { tail -30 /tmp/olddefconfig.log; exit 1; }

echo "-- 关键配置校验"
MISSING=0
chk_y() {
  if grep -q "^${1}=y" "$OUT_C/.config"; then printf '  OK   %s\n' "$1"
  else printf '  MISS %s\n' "$1"; MISSING=$((MISSING + 1)); fi
}
chk_n() {
  if grep -q "^# ${1} is not set" "$OUT_C/.config"; then printf '  OFF  %s\n' "$1"
  else printf '  !!   %s 应为关闭\n' "$1"; MISSING=$((MISSING + 1)); fi
}

echo " [必须关闭：会导致起不来 / 与原厂不符]"
chk_n CONFIG_SCHED_BORE
chk_n CONFIG_SCHED_CASS
chk_n CONFIG_LRU_GEN
chk_n CONFIG_KFENCE
chk_n CONFIG_DEBUG_LIST
chk_n CONFIG_BUG_ON_DATA_CORRUPTION
chk_n CONFIG_INIT_ON_ALLOC_DEFAULT_ON
chk_n CONFIG_DEVTMPFS_MOUNT
chk_n CONFIG_LOCALVERSION_AUTO
chk_n CONFIG_SIMTRAY_STATUS

echo " [必须开启：原厂即有]"
chk_y CONFIG_SCHED_WALT
chk_y CONFIG_EXT4_FS
chk_y CONFIG_FS_ENCRYPTION
chk_y CONFIG_BLK_DEV_DM
chk_y CONFIG_DM_CRYPT
chk_y CONFIG_DM_VERITY
chk_y CONFIG_SECURITY_SELINUX

if [ "${NO_FEATURES_P:-0}" != "1" ]; then
  echo " [必须开启：Droidspaces]"
  for s in CONFIG_PID_NS CONFIG_UTS_NS CONFIG_IPC_NS CONFIG_SYSVIPC CONFIG_POSIX_MQUEUE \
           CONFIG_DEVTMPFS CONFIG_VETH CONFIG_OVERLAY_FS CONFIG_USER_NS CONFIG_SECCOMP_FILTER \
           CONFIG_CGROUP_DEVICE CONFIG_CGROUP_PIDS CONFIG_KPROBES CONFIG_NF_TABLES; do
    chk_y "$s"
  done
fi

if [ "$MISSING" -ne 0 ]; then
  echo "!! 有 $MISSING 项不符合要求，停止编译"
  exit 1
fi

echo
echo "== [3/6] 应用内核补丁 =="
PATCHED=0
SKIPPED=0
for p in /work/scripts/patches/*.patch; do
  [ -e "$p" ] || continue
  echo "-- $(basename "$p")"
  out=$(patch -p1 --forward --batch --no-backup-if-mismatch < "$p" 2>&1) || true
  echo "$out"
  case "$out" in
    *"previously applied"*|*"Skipping patch"*|*"already applied"*)
      SKIPPED=$((SKIPPED + 1)) ;;
    *"No file to patch"*)
      echo "   !! 目标文件不存在，此补丁对本内核树不适用"
      SKIPPED=$((SKIPPED + 1)) ;;
    *FAILED*|*"Reversed"*)
      echo "!! 补丁失败：$(basename "$p")，查找 .rej：find $SRC_C -name '*.rej'"
      exit 1 ;;
    *) PATCHED=$((PATCHED + 1)) ;;
  esac
done
echo "新应用 $PATCHED 个，跳过 $SKIPPED 个"

echo
echo "== [4/6] 编译（-j$JOBS）=="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error"

echo
echo "== [5/6] 生成 Image =="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error" Image

echo
echo "== [6/6] 产物校验 =="
IMG="$OUT_C/arch/arm64/boot/Image"
[ -f "$IMG" ] || { echo "!! 未找到 $IMG"; exit 1; }
cp -f "$IMG" "$OUT_C/Image"
ls -lh "$OUT_C/Image"
echo "内核版本: $($MAKE_BASE -s kernelrelease 2>/dev/null || echo unknown)"
python3 - "$OUT_C/Image" <<'PYEOF' || true
import sys
d = open(sys.argv[1], 'rb').read(64)
print("Image magic(0x38):", d[0x38:0x3c])
sys.exit(0 if d[0x38:0x3c] == b'ARM\x64' else 1)
PYEOF
echo
echo "== 构建完成 =="
