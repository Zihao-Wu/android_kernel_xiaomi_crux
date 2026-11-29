#!/usr/bin/env bash
#
# build-kernel.sh — 为 crux (小米 9 Pro 5G, SM8150, 4.14) 编译带 Droidspaces
#                   (容器) 支持的非 GKI 内核。
#
# 关键设计：源码与构建产物放在 Docker 卷里，而不是 macOS 的 bind mount。
#   APFS 默认大小写不敏感，而这棵内核树里有 13 组仅大小写不同的文件
#   （xt_DSCP.c/xt_dscp.c、xt_HL.c/xt_hl.c、xt_TCPMSS.c/xt_tcpmss.c 等），
#   在 bind mount 上会被合并成一个，导致 "No rule to make target xt_DSCP.o"。
#   容器内的卷大小写敏感，行为与 Linux 主机一致。
#
# 用法：
#   ./scripts/build-kernel.sh                    # 首次自动解包源码
#   ./scripts/build-kernel.sh --reset            # 清掉卷里的源码与产物重来
#   DEFCONFIG=crux_stock_defconfig ./scripts/build-kernel.sh
#   JOBS=4 ./scripts/build-kernel.sh
#
# 产物：out/Image（未压缩，喂给 pack-boot.py）、logs/build-HHMMSS.log
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORKDIR=$(cd "$SCRIPT_DIR/.." && pwd)

KZIP="${KZIP:-$WORKDIR/kernel/android_kernel_xiaomi_crux-3.1.1.zip}"
KDIR_NAME="android_kernel_xiaomi_crux-3.1.1"
VOL="${VOL:-crux-kbuild-src}"
# 注意必须用 crux_stock_defconfig（6182 行，源自 MIUI 原厂 config）。
# 树里还有一个 crux_defconfig（894 行）是作者的精简开发配置，它没有
# CONFIG_EXT4_ENCRYPTION / FS_ENCRYPTION / *_CRUX 充电与指纹驱动，
# 编出来的内核能启动但 Android 挂不上加密的 /data，永远走不完开机流程
# （表现：屏幕黑、USB 不枚举，看起来像内核死了）。实测踩过这个坑。
DEFCONFIG="${DEFCONFIG:-crux_stock_defconfig}"
# 工具链镜像：clang + ld.lld（依据树内 build.config.common）。
# crux-kbuild:bookworm 是 GCC 12 版，编出来的内核刷进去起不来，别再用了。
IMAGE="${IMAGE:-crux-kbuild:clang}"
# 并行度：Docker Desktop 默认只给 ~8GB 内存，-j10 编大配置会被 OOM killer
# 静默杀死（日志里只有 "Error 2"、没有 "Error 1"，很容易误判成代码错误）。
# 默认压到 6。
JOBS="${JOBS:-6}"

mkdir -p "$WORKDIR/out" "$WORKDIR/logs"
LOG="$WORKDIR/logs/build-$(date +%H%M%S).log"

docker image inspect "$IMAGE" >/dev/null 2>&1 || {
  echo "错误：镜像 $IMAGE 不存在，先执行：" >&2
  echo "  docker build --platform linux/arm64 -f scripts/Dockerfile -t $IMAGE scripts" >&2
  exit 1
}
[ -f "$KZIP" ] || { echo "错误：找不到源码包 $KZIP" >&2; exit 1; }

if [ "${1:-}" = "--reset" ]; then
  echo "重置构建卷 $VOL ..."
  docker volume rm "$VOL" >/dev/null 2>&1 || true
fi
docker volume create "$VOL" >/dev/null

echo "镜像: $IMAGE"
echo "卷  : $VOL"
echo "配置: $DEFCONFIG"
echo "日志: $LOG"
echo

set +e
set -o pipefail
docker run --rm --platform linux/arm64 \
  -v "$VOL":/src \
  -v "$WORKDIR":/work \
  -w /work \
  -e SRC_C="/src/$KDIR_NAME" \
  -e OUT_C="/src/out" \
  -e DEFCONFIG_P="$DEFCONFIG" \
  -e JOBS_P="$JOBS" \
  -e KZIP_C="/work/kernel/android_kernel_xiaomi_crux-3.1.1.zip" \
  -e NO_FEATURES_P="${NO_FEATURES:-0}" \
  "$IMAGE" bash /work/scripts/inner-build.sh 2>&1 | tee "$LOG"
rc=$?
set +o pipefail
set -e

if [ "$rc" -ne 0 ]; then
  echo
  echo "构建失败（rc=${rc}），日志：$LOG" >&2
  tail -30 "$LOG" >&2
  exit "$rc"
fi

# 注意：不能用 `docker run ... cp /src/out/Image /work/out/Image`
# macOS Docker Desktop 的 VirtioFS 在容器内覆盖写绑定挂载的大文件时会报
#   cp: error deallocating '...': Invalid argument
# 并且静默写出一份截断的文件（实测 40MB 只落地 37MB）。
# 改成容器 stdout 重定向到宿主机文件，走的是管道而非 VirtioFS 写入。
docker run --rm --platform linux/arm64 -v "$VOL":/src "$IMAGE" \
  cat /src/out/Image > "$WORKDIR/out/Image.stream"
mv -f "$WORKDIR/out/Image.stream" "$WORKDIR/out/Image"

# 完整性校验：容器内大小 == 宿主机大小，且 0x38 处是 arm64 magic。
# 注意不要用 header 0x10 的 image_size 判等 —— 它含 .bss，必然大于文件大小
# （原厂 Image 也是 file=37754896 / image_size=44228608）。
SRC_SZ=$(docker run --rm --platform linux/arm64 -v "$VOL":/src "$IMAGE" stat -c%s /src/out/Image)
DST_SZ=$(stat -f%z "$WORKDIR/out/Image")
[ "$SRC_SZ" = "$DST_SZ" ] || {
  echo "!! 提取不完整：容器 $SRC_SZ B vs 宿主机 $DST_SZ B" >&2; exit 1; }
python3 - "$WORKDIR/out/Image" <<'PY'
import sys
p = sys.argv[1]
d = open(p, 'rb').read()
if d[0x38:0x3c] != b'ARM\x64':
    sys.exit(f"!! {p} 不是 arm64 Image")
print(f"  完整性 OK：{len(d)} B，arm64 magic 正确")
PY
ls -lh "$WORKDIR/out/Image"
echo
echo "OK: $WORKDIR/out/Image"
echo "下一步：./scripts/pack-boot.py --stock firmware/boot.img --image out/Image --out out/boot-droidspaces.img"
