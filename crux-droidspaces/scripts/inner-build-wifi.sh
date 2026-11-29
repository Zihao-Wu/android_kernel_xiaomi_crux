#!/usr/bin/env bash
# inner-build-wifi.sh — 在 v3real 配方基础上把 qcacld WiFi 驱动 built-in 进内核
# 与 inner-build-v3real.sh 的区别：
#   1) 不调用 patch-module-loading.py（那份全局放行补丁是卡开机元凶；built-in 不需要）
#   2) 叠加 wifi-builtin.config（CONFIG_QCA_CLD_WLAN=y）
#   3) 输出到独立目录 out-v3real-wifi，不覆盖当前能用的 out-v3real
# env: SRC_C / OUT_C / JOBS_P / WORK_D
set -eu
export LC_ALL=C

SRC="${SRC_C:-/src/android_kernel_xiaomi_crux-3.1.1}"
OUT="${OUT_C:-/src/out-v3real-wifi}"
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
# 注意：绝不调用 patch-module-loading.py —— 那会全局放行所有 vendor 模块导致卡开机

echo "== [1/6] 载入真实 4.14.180 配置 =="
mkdir -p "$OUT"
cp "$WORK/scripts/config-4.14.180.real" "$OUT/.config"
echo "   基线行数: $(grep -cE '^CONFIG_' "$OUT/.config")"

echo "== [2/6] 叠加容器片段 + WiFi built-in + olddefconfig =="
cat "$WORK/scripts/container-v3.config" >> "$OUT/.config"
cat "$WORK/scripts/wifi-builtin.config" >> "$OUT/.config"
mkdir -p "$WORK/logs"
$MAKE_BASE olddefconfig > "$WORK/logs/wifi-olddefconfig.log" 2>&1 || { tail -40 "$WORK/logs/wifi-olddefconfig.log"; exit 1; }

# SM8150 核心掩码（同 v3real）
sed -i \
  -e 's/^CONFIG_LITTLE_CPU_MASK=$/CONFIG_LITTLE_CPU_MASK=15/' \
  -e 's/^CONFIG_BIG_CPU_MASK=$/CONFIG_BIG_CPU_MASK=112/' \
  -e 's/^CONFIG_PRIME_CPU_MASK=$/CONFIG_PRIME_CPU_MASK=128/' \
  "$OUT/.config"
for kv in LITTLE_CPU_MASK=15 BIG_CPU_MASK=112 PRIME_CPU_MASK=128; do
  s=${kv%%=*}; v=${kv#*=}
  if ! grep -q "^CONFIG_${s}=" "$OUT/.config"; then echo "CONFIG_${s}=${v}" >> "$OUT/.config"; fi
done
echo "   CPU_MASK: $(grep -E 'CPU_MASK' "$OUT/.config" | tr '\n' ' ')"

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
chk QCA_CLD_WLAN y
chkoff RANDOMIZE_BASE; chkoff RELOCATABLE; chkoff MODVERSIONS
echo "   MISSING=$MISSING"
[ "$MISSING" -eq 0 ] || { echo "!! 关键项不达标，中止"; exit 1; }

echo "== [3/6] 编译 Image -j$JOBS =="
$MAKE_BASE -j"$JOBS" Image > "$WORK/logs/wifi-build.log" 2>&1 || { tail -100 "$WORK/logs/wifi-build.log"; exit 1; }

echo "== [4/6] 校验 WiFi 驱动确实编进 Image =="
IMG="$OUT/arch/arm64/boot/Image"
[ -f "$IMG" ] || { echo "!! 未生成 Image"; exit 1; }
ls -lh "$IMG"
md5sum "$IMG"
# qcacld built-in 后 Image 里应有 hdd/qdf/wlan 符号
SYM=$(strings -a "$IMG" 2>/dev/null | grep -icE 'wlan_hdd|hdd_init|qdf_status|ol_if_ath' || true)
echo "   qcacld 符号计数: $SYM"
[ "$SYM" -gt 10 ] || { echo "!! Image 里几乎无 qcacld 符号，WiFi 驱动可能没编进去"; exit 1; }
python3 - "$IMG" <<'PYEOF'
import sys, struct
d = open(sys.argv[1], 'rb').read(64)
print("Image magic@0x38:", d[0x38:0x3c])
print("text_offset:", hex(struct.unpack('<Q', d[8:16])[0]))
print("image_size:", struct.unpack('<Q', d[16:24])[0])
PYEOF

echo "== [5/6] ELF 链接校验 =="
$WORK/../scripts/check-link.sh 2>/dev/null || true
echo "kernelrelease: $($MAKE_BASE -s kernelrelease 2>/dev/null)"

echo "== [6/6] 复制 Image 到 work/out =="
mkdir -p "$WORK/out"
cp -f "$IMG" "$WORK/out/Image-wifi.bin"
ls -lh "$WORK/out/Image-wifi.bin"
