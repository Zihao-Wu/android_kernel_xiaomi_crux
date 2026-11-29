#!/usr/bin/env bash
#
# make-boot.sh —— 把 out/Image 打成可刷入的 boot.img（含 Magisk root）
#
# 全程在 arm64 容器内完成，因为 magiskboot 是 arm64 Linux ELF。
# 产物：out/boot-droidspaces-magisk.img
#
# 用法：./scripts/make-boot.sh [--kernel out/Image] [--kernel-only]
#   --kernel-only  只换内核、不注入 Magisk（用于先验证内核能否开机）
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
WORKDIR=$(cd "$SCRIPT_DIR/.." && pwd)
IMAGE="${IMAGE:-crux-kbuild:clang}"

KERNEL="$WORKDIR/out/Image"
OUTNAME="boot-droidspaces-magisk.img"
MODE="magisk"

while [ $# -gt 0 ]; do
  case "$1" in
    --kernel) KERNEL="$2"; shift 2 ;;
    --kernel-only) MODE="kernel"; shift ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

[ -f "$KERNEL" ] || { echo "错误：找不到内核 $KERNEL" >&2; exit 1; }
[ -f "$WORKDIR/firmware/boot.img" ] || { echo "错误：找不到原厂 firmware/boot.img" >&2; exit 1; }

# 统一成绝对路径，否则下面的「必须位于 WORKDIR 之内」判断会误判相对路径
case "$KERNEL" in
  /*) ;;
  *) KERNEL="$(cd "$(dirname "$KERNEL")" && pwd)/$(basename "$KERNEL")" ;;
esac

case "$MODE" in
  magisk) OUT="$WORKDIR/out/$OUTNAME" ;;
  kernel) OUT="$WORKDIR/out/boot-droidspaces-kernelonly.img" ;;
esac

echo "内核: $KERNEL ($(stat -f%z "$KERNEL") B)"
echo "模式: $MODE"
echo "输出: $OUT"
echo

# 容器内只挂了 $WORKDIR，内核必须在其之下
case "$KERNEL" in
  "$WORKDIR"/*) KERNEL_REL="${KERNEL#$WORKDIR/}" ;;
  *) echo "错误：内核必须位于 $WORKDIR 之内（容器只挂载该目录）" >&2; exit 1 ;;
esac

mkdir -p "$WORKDIR/out"

if [ "$MODE" = "kernel" ]; then
  # 纯内核：沿用已通过逐字节自检的 pack-boot.py，不引入 ramdisk
  exec "$SCRIPT_DIR/pack-boot.py" --stock "$WORKDIR/firmware/boot.img" \
       --image "$KERNEL" --out "$OUT"
fi

# 输出先落到 Docker 卷，再用 stdout 流式取回。
# 直接让容器写绑定挂载会触发 VirtioFS 的
#   cp: error deallocating '...': Invalid argument
# 并静默产出截断文件。
VOLOUT="${VOLOUT:-crux-boot-out}"
docker volume create "$VOLOUT" >/dev/null

docker run --rm --platform linux/arm64 \
  -v "$VOLOUT":/out \
  -v "$WORKDIR":/work \
  -w /work \
  -e IMAGE_P="/work/$KERNEL_REL" \
  -e OUT_P="/out/$OUTNAME" \
  "$IMAGE" bash /work/scripts/inner-mkboot.sh

docker run --rm --platform linux/arm64 -v "$VOLOUT":/out "$IMAGE" \
  cat "/out/$OUTNAME" > "$OUT.stream"
mv -f "$OUT.stream" "$OUT"

SRC_SZ=$(docker run --rm --platform linux/arm64 -v "$VOLOUT":/out "$IMAGE" stat -c%s "/out/$OUTNAME")
DST_SZ=$(stat -f%z "$OUT")
[ "$SRC_SZ" = "$DST_SZ" ] || { echo "!! 提取不完整：$SRC_SZ vs $DST_SZ" >&2; exit 1; }

echo
ls -lh "$OUT"
echo
echo "下一步（注意本机 fastboot boot 是空操作，只能 flash）："
echo "  1) 先用 recovery 通道验证内核：./scripts/flash-part.sh recovery out/recovery-test.img"
echo "  2) 内核确认正常后再刷：./scripts/flash-part.sh boot $OUT --expect 4.14.357"
