#!/bin/sh
# 修正：White.txt 应放在白名单区(whitelist:true)，不是黑名单区
BASE=http://127.0.0.1:3000
COOKIE_RAW=$(curl -sS -i -X POST "$BASE/control/login" \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' | grep -i '^Set-Cookie:')
TOKEN=$(printf '%s' "$COOKIE_RAW" | sed -n 's/.*agh_session=\([^;]*\).*/\1/p')
[ -z "$TOKEN" ] && { echo NO_TOKEN; exit 1; }

echo "=== 删除黑名单区里的 White.txt (id=1795916503) ==="
curl -sS -X POST "$BASE/control/filtering/remove_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/White.txt","id":1795916503}' -w " rc=%{http_code}\n" | head -2

echo "=== 白名单区加入 White.txt ==="
curl -sS -X POST "$BASE/control/filtering/add_url" \
  -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
  --data '{"url":"http://127.0.0.1:8081/White.txt","name":"平稳版白名单(5410)","whitelist":true}' \
  -w "\nrc=%{http_code}\n" | head -3

echo "=== 清理失效的 file:// filters (id 1,2,3) ==="
for id in 1 2 3; do
  curl -sS -X POST "$BASE/control/filtering/remove_url" \
    -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
    --data "{\"url\":\"file:///opt/adguardhome/rules/Black.txt\",\"id\":$id}" -o /dev/null
  curl -sS -X POST "$BASE/control/filtering/remove_url" \
    -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
    --data "{\"url\":\"file:///opt/adguardhome/rules/White.txt\",\"id\":$id}" -o /dev/null
  curl -sS -X POST "$BASE/control/filtering/remove_url" \
    -H "Cookie: agh_session=$TOKEN" -H 'Content-Type: application/json' \
    --data "{\"url\":\"file:///opt/adguardhome/rules/ok.txt\",\"id\":$id}" -o /dev/null
done
echo "cleanup done"
