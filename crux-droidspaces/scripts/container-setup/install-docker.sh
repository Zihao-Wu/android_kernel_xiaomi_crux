#!/bin/sh
# 在 Droidspaces debian12 容器内执行：安装 Docker Engine + Compose 插件
set -e
echo "=== [1/5] apt update ==="
apt-get update -qq
echo "=== [2/5] 安装依赖 ==="
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  ca-certificates curl gnupg iptables uidmap 2>&1 | tail -5
echo "=== [3/5] 安装 docker.io ==="
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io 2>&1 | tail -8
echo "=== [4/5] 安装 compose 插件 ==="
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker-compose-plugin 2>&1 | tail -5 || true
echo "=== [5/5] 版本确认 ==="
docker --version
dockerd --version
docker compose version 2>/dev/null || echo "compose plugin: 未安装（可选）"
echo "=== DONE ==="
