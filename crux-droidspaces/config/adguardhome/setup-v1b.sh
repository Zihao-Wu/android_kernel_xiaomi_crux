#!/bin/sh
# AdGuard Home v1.0 初始化：address 用 IP:PORT 格式
set -e

try_config() {
  LABEL="$1"
  BODY="$2"
  echo "=== 尝试: $LABEL ==="
  printf '%s' "$BODY" > /tmp/agd-config.json
  RESP=$(curl -sS -X POST http://127.0.0.1:3000/control/install/configure \
    -H 'Content-Type: application/json' \
    --data-binary @/tmp/agd-config.json -w '\nHTTP_CODE=%{http_code}' 2>&1)
  echo "$RESP" | head -8
  if echo "$RESP" | grep -q 'HTTP_CODE=200'; then
    echo "SUCCESS: $LABEL"
    return 0
  fi
  return 1
}

try_config "A: address=IP:PORT" '{"dns":{"address":"0.0.0.0:53"},"web":{"address":"0.0.0.0:3000"},"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' && exit 0

try_config "B: web.address only" '{"web":{"address":"0.0.0.0:3000"},"dns":{"address":"0.0.0.0:53"},"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' && exit 0

try_config "C: 顶层 address" '{"address":"0.0.0.0:3000","username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' && exit 0

echo "=== 全部失败，打印响应体 ==="
curl -sS -X POST http://127.0.0.1:3000/control/install/configure \
  -H 'Content-Type: application/json' \
  --data-binary @/tmp/agd-config.json 2>&1 | head -20

echo "=== 检查 YAML ==="
ls -la /opt/adguardhome/conf/
