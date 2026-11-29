#!/bin/sh
# 清理所有旧 filter，用本地 httpd URL 重建
BASE=http://127.0.0.1:3000

COOKIE_RAW=$(curl -sS -i -X POST "$BASE/control/login" \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' | grep -i '^Set-Cookie:')
TOKEN=$(printf '%s' "$COOKIE_RAW" | sed -n 's/.*agh_session=\([^;]*\).*/\1/p')
[ -z "$TOKEN" ] && { echo NO_TOKEN; exit 1; }
echo "token_len=${#TOKEN}"

echo "=== 当前 filters ==="
curl -sS "$BASE/control/filtering/status" -H "Cookie: agh_session=$TOKEN" > /tmp/fstatus.json
cat /tmp/fstatus.json | head -c 800
echo ""

echo "=== 删除所有 blocklist filters ==="
for id in $(grep -oE '"id":[0-9]+' /tmp/fstatus.json | grep -oE '[0-9]+' | sort -u); do
  echo "deleting $id"
  curl -sS -X POST "$BASE/control/filtering/remove_url" \
    -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
    --data "{\"url\":\"\",\"id\":$id}" -w " rc=%{http_code}\n" | head -2
done

echo "=== 删除所有 whitelist filters ==="
for id in $(grep -oE '"id":[0-9]+' /tmp/fstatus.json | grep -oE '[0-9]+' | sort -u); do
  curl -sS -X POST "$BASE/control/filtering/remove_url" \
    -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
    --data "{\"url\":\"\",\"id\":$id,\"whitelist\":true}" -o /dev/null
done

echo "=== 添加黑名单 Black.txt ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/Black.txt","name":"平稳版黑名单(52万)","whitelist":false}' \
  -w "\nrc=%{http_code}\n" | head -3

echo "=== 添加白名单 White.txt ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/White.txt","name":"平稳版白名单(5410)","whitelist":false}' \
  -w "\nrc=%{http_code}\n" | head -3

echo "=== 添加白名单 ok.txt ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/ok.txt","name":"BlueSkyXN补充白名单","whitelist":true}' \
  -w "\nrc=%{http_code}\n" | head -3

echo "=== 最终状态 ==="
curl -sS "$BASE/control/filtering/status" -H "Cookie: agh_session=$TOKEN" > /tmp/fstatus2.json
head -c 1000 /tmp/fstatus2.json
echo ""
