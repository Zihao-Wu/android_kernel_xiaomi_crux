#!/bin/sh
# 在 Uptime Kuma 容器内执行：创建管理员用户
HASH=$(node -e 'const b=require("/app/node_modules/bcryptjs"); console.log(b.hashSync("CHANGE_ME_KUMA_PW",10))')
echo "hash=$HASH"
sqlite3 /app/data/kuma.db "INSERT OR REPLACE INTO user(id,username,password,active,timezone) VALUES(1,'admin','$HASH',1,'Asia/Shanghai');"
echo "=== users ==="
sqlite3 /app/data/kuma.db "select id,username,active,timezone from user;"
