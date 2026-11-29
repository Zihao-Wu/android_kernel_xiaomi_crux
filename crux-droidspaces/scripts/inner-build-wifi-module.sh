#!/usr/bin/env bash
# inner-build-wifi-module.sh — 在容器内把 qcacld-3.0 编成 .ko
#
# 目标：保留当前已验证可开机的 boot-working-v3real.img 不变，只产出一个
# 与 4.14.357-perf 内核同树编译的 qca_cld3_wlan.ko，交给 Magisk 覆盖
# /vendor/lib/modules 里的原厂 4.14.180 模块。这样既避开 built-in 卡 logo，
# 又避开原厂 .ko 的签名/vermagic/ABI 三道锁。
set -euo pipefail
export LC_ALL=C

SRC="${SRC_C:-/src/android_kernel_xiaomi_crux-3.1.1}"
OUT="${OUT_C:-/src/out-v3real-wlanmod}"
JOBS="${JOBS_P:-6}"
WORK="${WORK_D:-/work}"

cd "$SRC"
echo "== [0/6] 源码 =="
head -4 Makefile | tr '\n' ' '; echo

MAKE_BASE="make ARCH=arm64 O=$OUT \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf- \
  KCFLAGS=-Wno-error"

echo "== [0.5/6] 修补 v3 树（幂等，不含全局放行补丁）=="
python3 "$WORK/scripts/patch-v3.py" "$SRC"

echo "== [1/6] 载入真实 4.14.180 配置 =="
mkdir -p "$OUT"
cp "$WORK/scripts/config-4.14.180.real" "$OUT/.config"
echo "   基线行数: $(grep -cE '^CONFIG_' "$OUT/.config")"

echo "== [2/6] 叠加容器片段 + WiFi 模块配置 + olddefconfig =="
cat "$WORK/scripts/container-v3.config" >> "$OUT/.config"
cat "$WORK/scripts/wifi-module.config" >> "$OUT/.config"
mkdir -p "$WORK/logs"
$MAKE_BASE olddefconfig > "$WORK/logs/wlanmod-olddefconfig.log" 2>&1 || {
  tail -60 "$WORK/logs/wlanmod-olddefconfig.log"; exit 1;
}

sed -i \
  -e 's/^CONFIG_LITTLE_CPU_MASK=$/CONFIG_LITTLE_CPU_MASK=15/' \
  -e 's/^CONFIG_BIG_CPU_MASK=$/CONFIG_BIG_CPU_MASK=112/' \
  -e 's/^CONFIG_PRIME_CPU_MASK=$/CONFIG_PRIME_CPU_MASK=128/' \
  "$OUT/.config"
for kv in LITTLE_CPU_MASK=15 BIG_CPU_MASK=112 PRIME_CPU_MASK=128; do
  s=${kv%%=*}; v=${kv#*=}
  if ! grep -q "^CONFIG_${s}=" "$OUT/.config"; then echo "CONFIG_${s}=${v}" >> "$OUT/.config"; fi
done

echo "== [2.5/6] 关键项校验 =="
MISSING=0
chk() {
  local s=$1 want=${2:-y} val
  val=$(grep -E "^CONFIG_${s}=" "$OUT/.config" | head -1 | cut -d= -f2- || true)
  if [ "$val" = "$want" ]; then printf '  OK   %-32s = %s\n' "$s" "$want"
  else printf '  MISS %-32s want=%s got=%s\n' "$s" "$want" "${val:-<无>}"; MISSING=$((MISSING+1)); fi
}
chkoff() {
  local s=$1
  if grep -qE "^# CONFIG_${s} is not set" "$OUT/.config" || ! grep -qE "^CONFIG_${s}=" "$OUT/.config"; then
    printf '  OK   %-32s = off\n' "$s"
  else printf '  MISS %-32s should OFF\n' "$s"; MISSING=$((MISSING+1)); fi
}
chk NAMESPACES y; chk PID_NS y; chk IPC_NS y; chk UTS_NS y; chk USER_NS y; chk NET_NS y
chk SYSVIPC y; chk POSIX_MQUEUE y; chk OVERLAY_FS y; chk VETH y; chk BRIDGE y
chk CGROUP_DEVICE y; chk CGROUP_PIDS y
chk SCSI_UFS_CRYPTO_QTI y; chk QPNP_SMB5 y
chk DM_VERITY y; chk DM_VERITY_FEC y; chk BLK_DEV_DM_BUILTIN y
chk ICNSS y; chk ICNSS_QMI y
chk QCA_CLD_WLAN m
chkoff RANDOMIZE_BASE; chkoff RELOCATABLE; chkoff MODVERSIONS; chkoff USB_PD_POLICY
echo "   MISSING=$MISSING"
[ "$MISSING" -eq 0 ] || { echo "!! 关键项不达标，中止"; exit 1; }

echo "== [3/6] 准备模块构建环境（不编 Image，避免 netfilter 大小写老问题）=="
$MAKE_BASE modules_prepare > "$WORK/logs/wlanmod-prepare.log" 2>&1 || {
  tail -80 "$WORK/logs/wlanmod-prepare.log"; exit 1;
}

echo "== [4/6] 编译 modules（qcacld .ko）=="
$MAKE_BASE -j"$JOBS" modules > "$WORK/logs/wlanmod-modules.log" 2>&1 || {
  tail -120 "$WORK/logs/wlanmod-modules.log"; exit 1;
}

echo "== [5/6] 提取 wlan.ko =="
KO=$(find "$OUT" -name 'wlan.ko' -type f | head -1)
[ -n "$KO" ] || { echo "!! 没找到 wlan.ko"; exit 1; }
ls -lh "$KO"
md5sum "$KO"

mkdir -p "$WORK/out"
cp -f "$KO" "$WORK/out/qca_cld3_wlan.ko"
chmod 644 "$WORK/out/qca_cld3_wlan.ko"
# 未裁剪时 ~239MB（全是 DWARF）；裁掉调试符号后 ~8MB，模块签名段保留。
llvm-strip --strip-debug "$WORK/out/qca_cld3_wlan.ko" 2>/dev/null || \
  strip --strip-debug "$WORK/out/qca_cld3_wlan.ko" 2>/dev/null || true
ls -lh "$WORK/out/qca_cld3_wlan.ko"
md5sum "$WORK/out/qca_cld3_wlan.ko"

echo "== [6/6] vermagic / 符号检查 =="
if command -v modinfo >/dev/null 2>&1; then
  modinfo -F vermagic "$WORK/out/qca_cld3_wlan.ko" || true
  modinfo -F depends "$WORK/out/qca_cld3_wlan.ko" || true
fi
strings -a "$WORK/out/qca_cld3_wlan.ko" | grep -m1 -E '4\.14\.357|vermagic' || true
echo "kernelrelease: $($MAKE_BASE -s kernelrelease 2>/dev/null)"
