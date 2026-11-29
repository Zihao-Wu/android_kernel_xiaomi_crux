#!/bin/sh
# 一次性提交所有可能的字段组合
set -e
cat > /tmp/agd-config.json <<'JSON'
{
  "address": "0.0.0.0:3000",
  "http_port": 3000,
  "web_port": 3000,
  "dns_port": 53,
  "port": 3000,
  "web": {"address": "0.0.0.0:3000", "port": 3000},
  "dns": {"address": "0.0.0.0:53", "port": 53, "bind_hosts": ["0.0.0.0"]},
  "username": "admin",
  "password": "CHANGE_ME_ADGUARD_PW"
}
JSON
echo "=== 提交组合字段 ==="
curl -sS -i -X POST http://127.0.0.1:3000/control/install/configure \
  -H 'Content-Type: application/json' \
  --data-binary @/tmp/agd-config.json 2>&1 | head -20
echo "=== YAML 检查 ==="
sleep 2
ls -la /opt/adguardhome/conf/
head -15 /opt/adguardhome/conf/AdGuardHome.yaml 2>/dev/null || echo "NO_YAML"
