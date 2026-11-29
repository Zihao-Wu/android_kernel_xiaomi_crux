#!/bin/sh
# 只给 port，不给 address
set -e
try() {
  echo "=== $1 ==="
  printf '%s' "$2" > /tmp/agd-config.json
  curl -sS -X POST http://127.0.0.1:3000/control/install/configure \
    -H 'Content-Type: application/json' \
    --data-binary @/tmp/agd-config.json -w '\nHTTP_CODE=%{http_code}\n' 2>&1 | head -6
}

try "A: web.port+dns.port，无 address" '{"web":{"port":3000},"dns":{"port":53},"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}'

echo "=== YAML 检查 ==="
sleep 2
ls -la /opt/adguardhome/conf/
head -12 /opt/adguardhome/conf/AdGuardHome.yaml 2>/dev/null || echo NO_YAML
