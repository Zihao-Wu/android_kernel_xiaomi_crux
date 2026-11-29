#!/bin/sh
# 修正上游 DNS 为纯 plain DNS（去掉不通的 DoH）
BASE=http://127.0.0.1:3000
COOKIE_RAW=$(curl -sS -i -X POST "$BASE/control/login" \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' | grep -i '^Set-Cookie:')
TOKEN=$(printf '%s' "$COOKIE_RAW" | sed -n 's/.*agh_session=\([^;]*\).*/\1/p')
[ -z "$TOKEN" ] && { echo NO_TOKEN; exit 1; }

echo "=== 设置上游 DNS ==="
curl -sS -X POST "$BASE/control/dns_config" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"upstream_dns":["223.5.5.5","119.29.29.29","114.114.114.114"],"bootstrap_dns":["223.5.5.5","119.29.29.29"]}' \
  -w "\nrc=%{http_code}\n" | head -5

echo "=== 验证 DNS 查询 ==="
sleep 2
