#!/bin/sh
# Fix AdGuard Home login: live YAML has `name: ""` (empty username).
# AdGuard Home v0.107.x user schema is `name:` + `password:` (NOT `username:`).
set -e
DS=/data/local/Droidspaces/bin/droidspaces

echo "=== before ==="
$DS --name=debian12 run docker exec adguard sh -c 'grep -A3 "^users:" /opt/adguardhome/conf/AdGuardHome.yaml'

$DS --name=debian12 run docker exec adguard sh -c \
  'sed -i "s/^  - name: \"\"/  - name: admin/" /opt/adguardhome/conf/AdGuardHome.yaml; grep -q "name: admin" /opt/adguardhome/conf/AdGuardHome.yaml || { echo "FAILED to set name"; exit 1; }'

echo "=== after ==="
$DS --name=debian12 run docker exec adguard sh -c 'grep -A3 "^users:" /opt/adguardhome/conf/AdGuardHome.yaml'

echo "=== restart adguard ==="
$DS --name=debian12 run docker restart adguard
