#!/bin/sh
# AdGuard Home v1.0 初始化：POST /control/install/configure
set -e

echo "=== [1] 探测 get_addresses ==="
curl -sS http://127.0.0.1:3000/control/install/get_addresses 2>&1 | head -c 400
echo ""

echo "=== [2] 提交完整配置 ==="
cat > /tmp/agd-config.json <<'JSON'
{
  "dns": {
    "bind_host": "0.0.0.0",
    "port": 53
  },
  "web": {
    "bind_host": "0.0.0.0",
    "port": 3000
  },
  "username": "admin",
  "password": "CHANGE_ME_ADGUARD_PW"
}
JSON
curl -sS -i -X POST http://127.0.0.1:3000/control/install/configure \
  -H 'Content-Type: application/json' \
  --data-binary @/tmp/agd-config.json 2>&1 | head -30

echo "=== [3] 检查 YAML ==="
sleep 2
ls -la /opt/adguardhome/conf/
echo "--- yaml head ---"
head -20 /opt/adguardhome/conf/AdGuardHome.yaml 2>/dev/null || echo "STILL_NO_YAML"
