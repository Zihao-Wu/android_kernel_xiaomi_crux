#!/bin/sh
# 在 Droidspaces debian12 容器内启动 dockerd
# 用法: sh /root/start-dockerd.sh   (在 droidspaces run/enter 里执行)
# 后台启动，日志 /var/log/dockerd.log
mkdir -p /var/log /etc/docker /var/lib/docker
if [ -f /etc/docker/daemon.json.new ]; then
  cp -f /etc/docker/daemon.json.new /etc/docker/daemon.json
fi
if pgrep -x dockerd >/dev/null 2>&1; then
  echo "dockerd 已在运行 pid=$(pgrep -x dockerd | head -1)"
  exit 0
fi
nohup dockerd > /var/log/dockerd.log 2>&1 &
echo "dockerd 启动中 pid=$!，日志 /var/log/dockerd.log"
i=0
while [ $i -lt 30 ]; do
  docker info >/dev/null 2>&1 && { echo "dockerd READY"; docker version --format '{{.Server.Version}}' 2>/dev/null; exit 0; }
  i=$((i+1)); sleep 1
done
echo "dockerd 未能就绪，日志末尾:"; tail -30 /var/log/dockerd.log; exit 1
