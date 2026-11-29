#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# inner-build-cruxp.sh — 在容器内用「小米官方 crux-p-oss 树 + 官方 crux_user_defconfig」
#                        编内核，只叠加容器必需项。
#
# 与之前失败路线的根本区别：
#   - 之前用第三方 4.14.357 树 + 从别处拷来的 config，符号名对不上、依赖悄悄丢失；
#   - 现在树和 defconfig 出自同一份官方发布，Kconfig 依赖天然自洽。
#
# 用法（在容器内）：
#   SRC_C=/src/crux-p OUT_C=/src/out-cruxp JOBS_P=6 bash inner-build-cruxp.sh
# ---------------------------------------------------------------------------
set -euo pipefail

SRC=${SRC_C:-/src/crux-p}
OUT=${OUT_C:-/src/out-cruxp}
JOBS=${JOBS_P:-6}
WORK=${WORK_D:-/work}

MAKE_BASE="make ARCH=arm64 O=$OUT \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf- \
  KCFLAGS=-Wno-error"

cd "$SRC"
mkdir -p "$OUT"

echo "== 0/5 修补宿主机工具兼容性 =="
python3 "$WORK/scripts/patch-cruxp.py" "$SRC"

echo "== 1/5 生成基线配置（crux_user_defconfig）=="
mkdir -p "$WORK/logs"
$MAKE_BASE crux_user_defconfig > "$WORK/logs/cruxp-dc.log" 2>&1 || { tail -30 "$WORK/logs/cruxp-dc.log"; exit 1; }
echo "   基线行数: $(grep -cE '^CONFIG_' "$OUT/.config")"

echo "== 2/5 叠加容器必需项 =="
cat "$WORK/scripts/container-plus.config" >> "$OUT/.config"
$MAKE_BASE olddefconfig > "$WORK/logs/cruxp-od.log" 2>&1 || { tail -30 "$WORK/logs/cruxp-od.log"; exit 1; }

echo "== 3/5 校验：容器项是否真的落地 =="
missing=0
check() {
  local sym=$1 want=${2:-y}
  local line
  line=$(grep -E "^(# )?${sym}( is not set|=)" "$OUT/.config" | head -1 || true)
  if [ -z "$line" ]; then
    printf "  !!   %-38s <配置里根本不存在（依赖不满足，被静默丢弃）>\n" "$sym"
    missing=$((missing+1))
  elif [ "$want" = "y" ] && ! grep -q "^${sym}=y" "$OUT/.config"; then
    printf "  !!   %-38s %s\n" "$sym" "$line"
    missing=$((missing+1))
  else
    printf "  OK   %-38s %s\n" "$sym" "$line"
  fi
}
for s in CONFIG_NAMESPACES CONFIG_UTS_NS CONFIG_IPC_NS CONFIG_USER_NS CONFIG_PID_NS CONFIG_NET_NS \
         CONFIG_CGROUPS CONFIG_MEMCG CONFIG_CGROUP_PIDS CONFIG_CGROUP_DEVICE CONFIG_CGROUP_FREEZER \
         CONFIG_CPUSETS CONFIG_CFS_BANDWIDTH CONFIG_OVERLAY_FS CONFIG_VETH CONFIG_BRIDGE \
         CONFIG_SECCOMP_FILTER CONFIG_SYSVIPC CONFIG_POSIX_MQUEUE \
         CONFIG_MEMBARRIER CONFIG_BPF_JIT CONFIG_BLK_DEV_LOOP CONFIG_TMPFS_POSIX_ACL \
         CONFIG_NF_NAT CONFIG_IP_NF_TARGET_MASQUERADE CONFIG_NETFILTER_XT_MATCH_ADDRTYPE; do
  check "$s"
done
echo "   ---- 缺失/未开: $missing 项 ----"

echo "== 4/5 反查：驱动侧基线是否还在（防止基线本身就残缺）=="
for s in CONFIG_MACH_XIAOMI_CRUX CONFIG_SCSI_UFS_QCOM_ICE CONFIG_PFK CONFIG_QPNP_SMB5_CRUX \
         CONFIG_QPNP_SMB5 CONFIG_EXTCON_USB_GPIO CONFIG_TRUSTY CONFIG_EXT4_FS CONFIG_MODVERSIONS; do
  printf "  %-36s %s\n" "$s" "$(grep -E "^(# )?${s}( is not set|=)" "$OUT/.config" | head -1 || true)"
done

echo "== 5/5 编译 Image =="
$MAKE_BASE -j"$JOBS" Image > "$WORK/logs/cruxp-build.log" 2>&1 || true
if [ -f "$OUT/arch/arm64/boot/Image" ]; then
  echo "   Image OK: $(stat -c %s "$OUT/arch/arm64/boot/Image") B"
  make -s ARCH=arm64 O="$OUT" kernelrelease 2>/dev/null | sed 's/^/   kernelrelease: /'
else
  echo "   编译失败，错误如下："
  grep -nE "error:|Error [0-9]|No such file" "$WORK/logs/cruxp-build.log" | head -25
  exit 1
fi
