#!/bin/sh
echo "=== Docker 环境最终验证 ==="
echo "[docker CLI]"; docker --version
echo "[dockerd]"; PID=$(pgrep -x dockerd | head -1); if [ -n "$PID" ]; then echo "running pid=$PID"; else echo "DOWN"; fi
echo "[docker info]"; docker info 2>/dev/null | grep -E "Storage Driver|Cgroup Driver|Server Version"
echo "[images]"; docker images --format "{{.Repository}}:{{.Tag}}  {{.Size}}" 2>/dev/null | head -10
echo "[systemd]"; systemctl is-enabled docker.service 2>/dev/null
echo "[compose]"; docker-compose version 2>/dev/null | head -1
echo "[kernel]"; uname -r
echo "[disk]"; df -h /var/lib/docker 2>/dev/null | tail -1
echo "=== 验证完成 ==="
