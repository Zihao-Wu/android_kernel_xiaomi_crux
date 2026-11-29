#!/bin/sh
# 捕获 setup API 的完整响应头与响应体
echo "=== GET / (follow redirects) ==="
curl -sSIL http://127.0.0.1:3000/ 2>&1 | head -20

echo "=== POST /control/setup with -i ==="
curl -sS -i -X POST http://127.0.0.1:3000/control/setup \
  -H 'Content-Type: application/json' \
  --data '{"web":{"port":3000,"address":"0.0.0.0"},"dns":{"port":53,"address":"0.0.0.0"},"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' \
  2>&1 | head -40

echo "=== conf dir after ==="
ls -la /opt/adguardhome/conf/

echo "=== 尝试 /control/setup 不带 web/dns 嵌套 ==="
curl -sS -i -X POST http://127.0.0.1:3000/control/setup \
  -H 'Content-Type: application/json' \
  --data '{"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' \
  2>&1 | head -30
