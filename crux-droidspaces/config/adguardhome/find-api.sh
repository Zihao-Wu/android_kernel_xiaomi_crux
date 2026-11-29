#!/bin/sh
# 从 install 页面及 JS 中提取初始化 API 端点
echo "=== /control/install.html 大小 ==="
curl -sSL http://127.0.0.1:3000/control/install.html 2>/dev/null | wc -c

echo "=== 页面里的 script src ==="
curl -sSL http://127.0.0.1:3000/control/install.html 2>/dev/null | tr '>' '\n' | grep -oE 'src="[^"]+\.js"' | head -10

echo "=== 页面内联的 control 路径 ==="
curl -sSL http://127.0.0.1:3000/control/install.html 2>/dev/null | grep -oE '/control/[a-zA-Z0-9_/-]+' | sort -u | head -20

echo "=== 遍历 assets 里的 js，找 setup/first 相关 ==="
for js in $(curl -sSL http://127.0.0.1:3000/control/install.html 2>/dev/null | tr '>' '\n' | grep -oE 'src="[^"]+\.js"' | sed 's/src="//;s/"//'); do
  echo "--- $js ---"
  curl -sSL "http://127.0.0.1:3000$js" 2>/dev/null | grep -oE '/control/[a-zA-Z0-9_/-]+' | sort -u | head -20
done
