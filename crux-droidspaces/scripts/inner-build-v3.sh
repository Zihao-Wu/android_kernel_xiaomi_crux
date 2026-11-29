#!/usr/bin/env bash
# inner-build-v3.sh —— 用官方 v3 分支 + crux_defconfig 编译（作者本人路线）
#
# 与 inner-build.sh 的区别：
#   * 源码用干净的 git clone（/src/v3），不用 zip 解包树
#   * 配置用 arch/arm64/configs/crux_defconfig（作者自己的 defconfig）
#   * 不注入 fixup.config / droidspaces.config，先验证「能不能开机」
#
# 入参：SRC_C（默认 /src/v3）/ OUT_C（默认 /src/out-v3）/ JOBS_P
set -euo pipefail
export LC_ALL=C

SRC_C="${SRC_C:-/src/v3}"
OUT_C="${OUT_C:-/src/out-v3}"
JOBS="${JOBS_P:-$(nproc)}"

cd "$SRC_C"
echo "== [0/5] 源码 =="
git log --oneline -1 2>/dev/null || true
head -4 Makefile | tr '\n' ' '; echo

MAKE_BASE="make ARCH=arm64 O=$OUT_C \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf-"

echo
echo "== [1/5] 工具链 =="
clang --version | head -2
ld.lld --version | head -1

echo
echo "== [2/5] crux_defconfig =="
mkdir -p "$OUT_C"
$MAKE_BASE crux_defconfig 2>&1 | tail -5

echo "-- 关键项校验（olddefconfig 之后）"
$MAKE_BASE olddefconfig 2>&1 | tail -3
MISSING=0
for s in CONFIG_NAMESPACES CONFIG_USER_NS CONFIG_NET_NS CONFIG_PID_NS CONFIG_UTS_NS CONFIG_IPC_NS \
         CONFIG_OVERLAY_FS CONFIG_VETH CONFIG_BRIDGE CONFIG_BPF_JIT CONFIG_BPF_SYSCALL \
         CONFIG_SECCOMP CONFIG_MEMCG CONFIG_CGROUPS CONFIG_CGROUP_PIDS CONFIG_CGROUP_DEVICE \
         CONFIG_BLK_DEV_LOOP CONFIG_EXT4_FS CONFIG_FS_ENCRYPTION CONFIG_DM_VERITY \
         CONFIG_SECURITY_SELINUX CONFIG_BLK_INLINE_ENCRYPTION CONFIG_QTI_CRYPTO_COMMON \
         CONFIG_SCSI_UFS_CRYPTO_QTI CONFIG_SCHED_WALT; do
  if grep -q "^${s}=y" "$OUT_C/.config"; then printf '  OK   %s\n' "$s"
  else printf '  MISS %s\n' "$s"; MISSING=$((MISSING+1)); fi
done
echo "-- 配置行数: $(grep -cE '^CONFIG_' "$OUT_C/.config")  MISSING=$MISSING"
echo "-- 内核版本串:"
grep -E "^CONFIG_LOCALVERSION|---? " "$OUT_C/.config" | head -3 || true

if [ "$MISSING" -ne 0 ]; then
  echo "!! 有 $MISSING 项缺失，仍继续编译（defconfig 可能靠 Kconfig 默认值）"
fi

echo
echo "== [3/5] 编译 -j$JOBS =="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error -Wno-designated-init" 2>&1 | tail -60

echo
echo "== [4/5] Image =="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error -Wno-designated-init" Image 2>&1 | tail -20
IMG="$OUT_C/arch/arm64/boot/Image"
[ -f "$IMG" ] || { echo "!! 未生成 $IMG"; exit 1; }
cp -f "$IMG" "$OUT_C/Image"

echo
echo "== [5/5] 产物 =="
ls -l "$OUT_C/Image"
echo "kernelrelease: $($MAKE_BASE -s kernelrelease 2>/dev/null)"
python3 - "$OUT_C/Image" <<'PYEOF'
import sys
d = open(sys.argv[1], 'rb').read(64)
print("Image magic@0x38:", d[0x38:0x3c])
PYEOF
