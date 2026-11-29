#!/bin/sh
# AdGuard Home v1.0 初始化：扁平字段 dns_port / web_port / dns_addresses
set -e

echo "=== 提交扁平配置 ==="
cat > /tmp/agd-config.json <<'JSON'
{
  "dns_port": 53,
  "web_port": 3000,
  "username": "admin",
  "password": "CHANGE_ME_ADGUARD_PW"
}
JSON
curl -sS -i -X POST http://127.0.0.1:3000/control/install/configure \
  -H 'Content-Type: application/json' \
  --data-binary @/tmp/agd-config.json 2>&1 | head -20

echo "=== 检查 YAML ==="
sleep 2
ls -la /opt/adguardhome/conf/
echo "--- yaml ---"
head -30 /opt/adguardhome/conf/AdGuardHome.yaml 2>/dev/null || echo "STILL_NO_YAML"
