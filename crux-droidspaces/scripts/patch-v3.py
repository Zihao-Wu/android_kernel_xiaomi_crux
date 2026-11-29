#!/usr/bin/env python3
"""patch-v3.py — 修补 4.14.357 v3 树，使其能在 2026 clang/lld 下编译并静态链接。

与 patch-cruxp.py 的区别：v3 树 arch/arm64/Makefile 的链接参数是
  LDFLAGS_vmlinux += -shared -Bsymbolic -z notext $(call ld-option, --no-apply-dynamic-relocs)
而非 crux-p 的 `-pie -shared`。两者都必须去掉，改为静态链接。

幂等：重复执行不会叠加改动。
"""
import os
import sys
import re

ROOT = sys.argv[1] if len(sys.argv) > 1 else "/src/v3"
changed = []


def patch(rel, old, new, note):
    p = os.path.join(ROOT, rel)
    if not os.path.exists(p):
        print(f"  跳过（不存在）: {rel}")
        return
    s = open(p, encoding="utf-8", errors="surrogateescape").read()
    if old in s:
        open(p, "w", encoding="utf-8", errors="surrogateescape").write(s.replace(old, new, 1))
        changed.append(rel)
        print(f"  已修: {rel} —— {note}")
    elif new in s:
        print(f"  已修过: {rel}")
    else:
        print(f"  !! 未匹配: {rel} —— {note}")


print("== 修补 v3 树 ==")

# 1. SELinux classmap.h: PF_MAX 44/45 -> 46（现代 glibc PF_MAX=46）
# v3 树用的是 45，crux-p 用 44，两种都处理
import re as _re_cm
_cm = os.path.join(ROOT, "security/selinux/include/classmap.h")
if os.path.exists(_cm):
    _s = open(_cm, encoding="utf-8", errors="surrogateescape").read()
    _t = _re_cm.sub(r"#if PF_MAX > (?:44|45)(\n#error New address family defined)",
                    r"#if PF_MAX > 46\1", _s, count=1)
    if _t != _s:
        open(_cm, "w", encoding="utf-8", errors="surrogateescape").write(_t)
        changed.append("security/selinux/include/classmap.h")
        print("  已修: security/selinux/include/classmap.h —— PF_MAX -> 46")
    elif "#if PF_MAX > 46" in _s:
        print("  已修过: classmap.h")
    else:
        print("  !! 未匹配: classmap.h")

# 2. dtc yylloc 重复定义：GCC10+ -fno-common
p = os.path.join(ROOT, "scripts/dtc/Makefile")
if os.path.exists(p):
    s = open(p, encoding="utf-8", errors="surrogateescape").read()
    if "HOSTCFLAGS_DTC" in s and "-fcommon" not in s:
        # 在 HOSTCFLAGS_DTC 定义行末尾加 -fcommon
        t = re.sub(r"^(HOSTCFLAGS_DTC\s*:?=\s*.*)$", r"\1 -fcommon", s, flags=re.M)
        if t != s:
            open(p, "w", encoding="utf-8", errors="surrogateescape").write(t)
            changed.append("scripts/dtc/Makefile")
            print("  已修: scripts/dtc/Makefile —— -fcommon")
    else:
        print("  已修过/无需修: scripts/dtc/Makefile")

# 3. vmlinux 静态链接：去掉 -shared -Bsymbolic -z notext
_am = os.path.join(ROOT, "arch/arm64/Makefile")
if os.path.exists(_am):
    s = open(_am, encoding="utf-8", errors="surrogateescape").read()
    # v3 格式：LDFLAGS_vmlinux += -shared -Bsymbolic -z notext \
    #            $(call ld-option, --no-apply-dynamic-relocs)
    pat = re.compile(
        r"(LDFLAGS_vmlinux\s*\+=\s*)-shared -Bsymbolic -z notext\s*\\\n\s*\$\(call ld-option, --no-apply-dynamic-relocs\)"
    )
    if pat.search(s):
        s = pat.sub(r"\1# static link: removed -shared -Bsymbolic -z notext", s, count=1)
        open(_am, "w", encoding="utf-8", errors="surrogateescape").write(s)
        changed.append("arch/arm64/Makefile")
        print("  已修: arch/arm64/Makefile —— 去掉 -shared -z notext，静态链接")
    elif "static link: removed" in s or "# static link" in s:
        print("  已修过: arch/arm64/Makefile 链接参数")
    elif "-shared -Bsymbolic" in s:
        print("  !! 链接参数仍是 -shared 但未匹配正则，请人工检查")
    else:
        print("  已修过: arch/arm64/Makefile 链接参数")

# 4. 全树 ccflags -Werror -> -Wno-error
n = 0
for dirpath, _dirs, files in os.walk(ROOT):
    if "Makefile" not in files or "/.git" in dirpath:
        continue
    mp = os.path.join(dirpath, "Makefile")
    try:
        s = open(mp, encoding="utf-8", errors="surrogateescape").read()
    except OSError:
        continue
    t = re.sub(
        r"^((?:subdir-)?ccflags(?:-y)?\s*\+?=\s*)(.*?)\s*-Werror\b",
        lambda m: m.group(1) + m.group(2) + " -Wno-error", s, flags=re.M,
    )
    if t != s:
        open(mp, "w", encoding="utf-8", errors="surrogateescape").write(t)
        n += 1
print(f"  ccflags -Werror -> -Wno-error: {n} 个 Makefile")

print(f"== 共修改 {len(changed)} 处 ==")
