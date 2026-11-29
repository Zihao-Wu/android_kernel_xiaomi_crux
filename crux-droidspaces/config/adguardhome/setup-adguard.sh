#!/bin/sh
# 在容器内执行：通过 setup API 初始化 AdGuard Home
set -e
echo "=== [1] 访问初始化向导 ==="
curl -sS -o /dev/null -w "install_page_http=%{http_code}\n" http://127.0.0.1:3000/ || true

echo "=== [2] 提交初始化 ==="
RESP=$(curl -sS -X POST http://127.0.0.1:3000/control/setup \
  -H 'Content-Type: application/json' \
  --data '{"web":{"port":3000,"address":"0.0.0.0"},"dns":{"port":53,"address":"0.0.0.0"},"username":"admin","password":"CHANGE_ME_ADGUARD_PW"}' \
  -w '\nHTTP_CODE=%{http_code}')
echo "$RESP" | tail -5

echo "=== [3] 检查生成的 YAML ==="
ls -la /opt/adguardhome/conf/
grep -nE '^(dns|web|filters|upstream_dns|password|username|bind_host|port|address):' /opt/adguardhome/conf/AdGuardHome.yaml 2>/dev/null | head -40 || echo "NO_YAML"
