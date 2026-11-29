#!/bin/sh
# 通过 AdGuard Home API 更新 filter URL 为本地 httpd
set -e
BASE=http://127.0.0.1:3000

echo "=== 登录拿 token ==="
LOGIN=$(curl -sS -X POST "$BASE/control/login" \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}')
echo "$LOGIN" | head -c 200
echo ""

COOKIE_RAW=$(curl -sS -i -X POST "$BASE/control/login" \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' | grep -i '^Set-Cookie:')
TOKEN=$(printf '%s' "$COOKIE_RAW" | sed -n 's/.*agh_session=\([^;]*\).*/\1/p')
if [ -z "$TOKEN" ]; then echo "NO_TOKEN"; exit 1; fi
echo "token_len=${#TOKEN}"

echo "=== 当前 filters ==="
curl -sS "$BASE/control/filtering/status" -H "Cookie: agh_session=$TOKEN" | head -c 600
echo ""

echo "=== 更新 filter 1 URL ==="
curl -sS -X POST "$BASE/control/filtering/set_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/Black.txt","name":"平稳版黑名单(52万)","id":1,"enabled":true,"whitelist":false}' \
  -w "\nrc=%{http_code}\n" | head -5

echo "=== 新增 filter 2 (White) ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/White.txt","name":"平稳版白名单(5410)","whitelist":false}' \
  -w "\nrc=%{http_code}\n" | head -5

echo "=== 新增 filter 3 (ok) ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/ok.txt","name":"BlueSkyXN补充白名单","whitelist":true}' \
  -w "\nrc=%{http_code}\n" | head -5

echo "=== 刷新过滤规则 ==="
curl -sS -X POST "$BASE/control/filtering/refresh" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{}' -w "\nrc=%{http_code}\n" | head -5
