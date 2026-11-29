#!/bin/sh
# 修正 v1.0 迁移器把 bootstrap_dns 变成嵌套数组的问题
set -e
Y=/opt/adguardhome/conf/AdGuardHome.yaml

echo "=== before ==="
grep -n -A4 'bootstrap_dns:' "$Y" | head -6

# 用 sed 把 "    - - X" 改成 "    - X"，把后续 "      - Y" 改成 "    - Y"
# 仅处理 bootstrap_dns 段（line 13-16 附近）
python3 - "$Y" <<'PY'
import sys, re
p = sys.argv[1]
lines = open(p).read().split('\n')
out = []
in_boot = False
for line in lines:
    if line.strip() == 'bootstrap_dns:':
        in_boot = True
        out.append(line)
        continue
    if in_boot:
        s = line.lstrip()
        # bootstrap 段内的条目：统一为 4 空格 + "- IP"
        m = re.match(r'\s*-\s*-\s*(\S+)', line)
        if m:
            out.append('    - ' + m.group(1))
            continue
        m = re.match(r'\s+-\s+(\S+)', line)
        if m:
            out.append('    - ' + m.group(1))
            continue
        # 遇到非列表行，结束 bootstrap 段
        if s and not s.startswith('-'):
            in_boot = False
    out.append(line)
open(p, 'w').write('\n'.join(out))
print('fixed')
PY

echo "=== after ==="
grep -n -A4 'bootstrap_dns:' "$Y" | head -6

echo "=== check-config ==="
/opt/adguardhome/AdGuardHome --check-config -c "$Y" 2>&1 | head -8
