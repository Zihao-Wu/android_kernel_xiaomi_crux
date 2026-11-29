#!/bin/sh
# 在 debian12 容器内安装 Docker Compose v2 独立二进制（国内镜像）
set -e
mkdir -p /usr/local/lib/docker/cli-plugins
DEST=/usr/local/lib/docker/cli-plugins/docker-compose
rm -f "$DEST"
# 尝试多个源
for URL in \
  https://ghproxy.net/https://github.com/docker/compose/releases/download/v2.27.0/docker-compose-linux-aarch64 \
  https://github.com/docker/compose/releases/download/v2.27.0/docker-compose-linux-aarch64 ; do
  echo "尝试: $URL"
  if curl -fSL --connect-timeout 10 --max-time 180 -o "$DEST" "$URL"; then
    SZ=$(stat -c %s "$DEST" 2>/dev/null || echo 0)
    echo "下载大小: $SZ"
    if [ "$SZ" -gt 10000000 ]; then
      chmod +x "$DEST"
      docker compose version && echo "=== COMPOSE DONE ===" && exit 0
    fi
    echo "文件过小，重试下一个源"
  fi
done
echo "=== COMPOSE FAILED ==="
exit 1
