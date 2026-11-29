#!/usr/bin/env bash
# inner-build-v3real.sh — 容器内编译 4.14.357 v3 树
# 基线 = 设备真实 4.14.180 config + container-v3.config 片段
# 与 inner-build-v3.sh 区别：不用作者 defconfig，用真机 config，走静态链接
set -eu
export LC_ALL=C

SRC="${SRC_C:-/src/v3}"
OUT="${OUT_C:-/src/out-v3real}"
JOBS="${JOBS_P:-6}"
WORK="${WORK_D:-/work}"

cd "$SRC"
echo "== [0/5] 源码 =="
head -4 Makefile | tr '\n' ' '; echo

MAKE_BASE="make ARCH=arm64 O=$OUT \
  CC=clang LD=ld.lld \
  CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_COMPAT=arm-linux-gnueabihf- \
  KCFLAGS=-Wno-error"

echo "== [0.5/5] 修补 v3 树 =="
python3 "$WORK/scripts/patch-v3.py" "$SRC"
# 让内核接受原厂 vendor 预编译模块（.ko）：忽略签名强制 + vermagic
# 否则 qca_cld3_wlan.ko 加载失败 → WiFi 打不开
python3 "$WORK/scripts/patch-module-loading.py" "$SRC"

echo "== [1/5] 载入真实 4.14.180 配置 =="
mkdir -p "$OUT"
cp "$WORK/scripts/config-4.14.180.real" "$OUT/.config"
echo "   基线行数: $(grep -cE '^CONFIG_' "$OUT/.config")"

echo "== [2/5] 叠加容器片段 + olddefconfig =="
cat "$WORK/scripts/container-v3.config" >> "$OUT/.config"
mkdir -p "$WORK/logs"
$MAKE_BASE olddefconfig > "$WORK/logs/v3real-olddefconfig.log" 2>&1 || { tail -40 "$WORK/logs/v3real-olddefconfig.log"; exit 1; }

# SM8150 的 4+3+1 核心掩码：真实 config 里没有这三行，olddefconfig 会写空值，
# 导致 silentoldconfig 交互中止。必须在 olddefconfig 之后补上。
sed -i \
  -e 's/^CONFIG_LITTLE_CPU_MASK=$/CONFIG_LITTLE_CPU_MASK=15/' \
  -e 's/^CONFIG_BIG_CPU_MASK=$/CONFIG_BIG_CPU_MASK=112/' \
  -e 's/^CONFIG_PRIME_CPU_MASK=$/CONFIG_PRIME_CPU_MASK=128/' \
  "$OUT/.config"
for kv in LITTLE_CPU_MASK=15 BIG_CPU_MASK=112 PRIME_CPU_MASK=128; do
  s=${kv%%=*}; v=${kv#*=}
  if ! grep -q "^CONFIG_${s}=" "$OUT/.config"; then echo "CONFIG_${s}=${v}" >> "$OUT/.config"; fi
done
echo "   CPU_MASK 已补: $(grep -E 'CPU_MASK' "$OUT/.config" | tr '\n' ' ')"

echo "== [2.5/5] 关键项校验 =="
MISSING=0
chk() {
  local s=$1 want=${2:-y} val
  val=$(grep -E "^CONFIG_${s}=" "$OUT/.config" | head -1 | cut -d= -f2- || true)
  if [ "$val" = "$want" ]; then printf '  OK   %-32s = %s\n' "$s" "$want"
  else printf '  MISS %-32s want=%s got=%s\n' "$s" "$want" "${val:-<无>}"; MISSING=$((MISSING+1)); fi
}
chkoff() {
  local s=$1
  # bool 符号若被依赖方 select 关闭，Kconfig 可能完全不写这行 —— 视为 off
  if grep -qE "^# CONFIG_${s} is not set" "$OUT/.config" || ! grep -qE "^CONFIG_${s}=" "$OUT/.config"; then
    printf '  OK   %-32s = off\n' "$s"
  else printf '  MISS %-32s should OFF\n' "$s"; MISSING=$((MISSING+1)); fi
}
# v3(4.14.357) 老内核没有 CFS_BANDWIDTH 符号，Docker 的 --cpu 限额在此树不可用，
# 但不影响容器启动本身；从必需项里移除避免误判。
CHK_RELOC=$(grep -E "^CONFIG_RELOCATABLE=" "$OUT/.config" | cut -d= -f2- || true)
[ "$CHK_RELOC" = "y" ] && { echo "!! RELOCATABLE 仍为 y，静态链接会失败"; MISSING=$((MISSING+1)); }
chk NAMESPACES y; chk PID_NS y; chk IPC_NS y; chk UTS_NS y; chk USER_NS y; chk NET_NS y
chk SYSVIPC y; chk POSIX_MQUEUE y; chk OVERLAY_FS y; chk VETH y; chk BRIDGE y
chk CGROUP_DEVICE y; chk CGROUP_PIDS y
chk SCSI_UFS_CRYPTO_QTI y; chk QPNP_SMB5 y
chk DM_VERITY y; chk DM_VERITY_FEC y; chk BLK_DEV_DM_BUILTIN y
chkoff RANDOMIZE_BASE; chkoff RELOCATABLE; chkoff MODVERSIONS
echo "   MISSING=$MISSING"
[ "$MISSING" -eq 0 ] || { echo "!! 关键项不达标，中止"; exit 1; }

echo "== [3/5] 编译 Image -j$JOBS =="
$MAKE_BASE -j"$JOBS" Image > "$WORK/logs/v3real-build.log" 2>&1 || { tail -80 "$WORK/logs/v3real-build.log"; exit 1; }

echo "== [4/5] 校验产物 =="
IMG="$OUT/arch/arm64/boot/Image"
[ -f "$IMG" ] || { echo "!! 未生成 Image"; exit 1; }
ls -lh "$IMG"
md5sum "$IMG"
python3 - "$IMG" <<'PYEOF'
import sys, struct
d = open(sys.argv[1], 'rb').read(64)
print("Image magic@0x38:", d[0x38:0x3c])
print("text_offset:", hex(struct.unpack('<Q', d[8:16])[0]))
print("image_size:", struct.unpack('<Q', d[16:24])[0])
PYEOF

echo "== [5/5] ELF 链接校验 =="
$WORK/../scripts/check-link.sh 2>/dev/null || true
echo "kernelrelease: $($MAKE_BASE -s kernelrelease 2>/dev/null)"
