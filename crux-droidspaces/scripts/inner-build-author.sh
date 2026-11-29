#!/usr/bin/env bash
# inner-build-author.sh —— 以「作者真实配置」为基线编译
#
# 与 inner-build.sh 的区别：
#   基线   scripts/base-author.config  ← 从 ref/Mi9pro_kernel-v3.img 内核里抽出的
#                                      真实 .config（12378 行，该机唯一验证过能开机的配置）
#   叠加   scripts/author-plus.config  ← 仅容器必需项 + DEBUG_INFO 关闭
#
# 入参：SRC_C / OUT_C / JOBS_P
set -euo pipefail
export LC_ALL=C

SRC_C="${SRC_C:?}"
OUT_C="${OUT_C:?}"
JOBS="${JOBS_P:-$(nproc)}"

cd "$SRC_C"
echo "== [0/6] 源码 =="
head -4 Makefile | tr '\n' ' '; echo

MAKE_BASE="make ARCH=arm64 O=$OUT_C \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf-"

echo "== [1/6] 工具链 =="
clang --version | head -2
ld.lld --version | head -1

echo
echo "== [2/6] 配置 =="
mkdir -p "$OUT_C"
rm -f "$OUT_C/.config"
BASE=/work/scripts/base-author.config
[ -f "$BASE" ] || { echo "!! 缺少 $BASE"; exit 1; }
cp -f "$BASE" "$OUT_C/.config"
echo "基线 $BASE: $(grep -cE '^CONFIG_' "$OUT_C/.config") 个 CONFIG 行"

# CAF 的 CPU 拓扑掩码空值会让 kconfig 判 invalid
sed -i \
  -e 's/^CONFIG_LITTLE_CPU_MASK=$/CONFIG_LITTLE_CPU_MASK=15/' \
  -e 's/^CONFIG_BIG_CPU_MASK=$/CONFIG_BIG_CPU_MASK=112/' \
  -e 's/^CONFIG_PRIME_CPU_MASK=$/CONFIG_PRIME_CPU_MASK=128/' \
  "$OUT_C/.config"

cat /work/scripts/author-plus.config >> "$OUT_C/.config"
echo "叠加 author-plus.config"

$MAKE_BASE olddefconfig > /tmp/olddefconfig.log 2>&1 || { tail -30 /tmp/olddefconfig.log; exit 1; }

# LITTLE/BIG/PRIME_CPU_MASK 在基线里不存在，olddefconfig 会写成空值，
# 下一次 silentoldconfig 直接判 '' invalid 并把整个构建打回交互模式。必须在它之后再补一次。
for kv in LITTLE_CPU_MASK=15 BIG_CPU_MASK=112 PRIME_CPU_MASK=128; do
  k=${kv%%=*}; v=${kv#*=}
  if grep -q "^CONFIG_${k}=$" "$OUT_C/.config"; then
    sed -i "s/^CONFIG_${k}=$/CONFIG_${k}=${v}/" "$OUT_C/.config"
    echo "  补 ${k}=${v}"
  elif ! grep -q "^CONFIG_${k}=" "$OUT_C/.config"; then
    grep -q "^# CONFIG_${k} is not set" "$OUT_C/.config" || echo "CONFIG_${k}=${v}" >> "$OUT_C/.config"
  fi
done
$MAKE_BASE olddefconfig > /tmp/olddefconfig2.log 2>&1 || { tail -20 /tmp/olddefconfig2.log; exit 1; }

echo "-- 关键项校验"
FAIL=0
chk_y() {
  if grep -q "^${1}=y" "$OUT_C/.config"; then printf '  OK   %s\n' "$1"
  else printf '  !!   %s  期望 y\n' "$1"; FAIL=$((FAIL+1)); fi
}
chk_notn() {
  v=$(grep -E "^(# )?${1}( is not set|=)" "$OUT_C/.config" | head -1)
  case "$v" in *"is not set") printf '  !!   %s  %s\n' "$1" "$v"; FAIL=$((FAIL+1));; *) printf '  OK   %s\n' "$1";; esac
}

echo " [与开机的硬件强相关]"
for s in CONFIG_QPNP_SMB5 CONFIG_EXT4_FS_POSIX_ACL CONFIG_EXTCON_USB_GPIO \
         CONFIG_BLK_INLINE_ENCRYPTION CONFIG_FS_ENCRYPTION_INLINE_CRYPT \
         CONFIG_QTI_CRYPTO_COMMON CONFIG_QTI_CRYPTO_TZ CONFIG_SCSI_UFS_CRYPTO_QTI \
         CONFIG_DM_DEFAULT_KEY CONFIG_SECURITY_SELINUX CONFIG_DM_VERITY CONFIG_EXT4_FS; do
  chk_y "$s"
done

echo " [容器必需]"
for s in CONFIG_USER_NS CONFIG_PID_NS CONFIG_UTS_NS CONFIG_IPC_NS CONFIG_NET_NS \
         CONFIG_OVERLAY_FS CONFIG_VETH CONFIG_BRIDGE CONFIG_CGROUP_PIDS CONFIG_CGROUP_DEVICE \
         CONFIG_SECCOMP_FILTER CONFIG_BPF_JIT CONFIG_POSIX_MQUEUE CONFIG_SYSVIPC \
         CONFIG_BLK_DEV_LOOP CONFIG_MEMBARRIER; do
  chk_y "$s"
done

echo " [应关闭]"
for s in CONFIG_DEBUG_INFO CONFIG_LOCALVERSION_AUTO; do
  if grep -q "^# ${s} is not set" "$OUT_C/.config"; then printf '  OFF  %s\n' "$s"
  else printf '  !!   %s 仍为开\n' "$s"; fi
done

echo "  -> 不符合项: $FAIL"
[ "$FAIL" -eq 0 ] || { echo "!! 有关键项不满足，停止"; exit 1; }

echo
echo "== [3/6] 兼容垫片 =="
python3 /work/scripts/apply-shim.py "$SRC_C" || true

echo
echo "== [4/6] 编译 -j$JOBS =="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error" 2>&1 | tail -40

echo
echo "== [5/6] Image =="
$MAKE_BASE -j"$JOBS" KCFLAGS="-Wno-error" Image 2>&1 | tail -10
IMG="$OUT_C/arch/arm64/boot/Image"
[ -f "$IMG" ] || { echo "!! 未生成 $IMG"; exit 1; }
cp -f "$IMG" "$OUT_C/Image"

echo
echo "== [6/6] 产物 =="
ls -l "$OUT_C/Image"
echo "kernelrelease: $($MAKE_BASE -s kernelrelease 2>/dev/null)"
echo "== 完成 =="
