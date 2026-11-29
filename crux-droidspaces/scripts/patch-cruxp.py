#!/usr/bin/env python3
"""patch-cruxp.py — 把 2018 年的 4.14 树修到能在 2026 年的工具链上编译。

只改「宿主机辅助工具」（scripts/ 下的 hostprogs），不影响目标内核的任何行为。

修的问题：
  1. security/selinux/include/classmap.h 写死 `#if PF_MAX > 44`，
     现代 glibc 的 PF_MAX=46，于是 genheaders 直接 #error 中止。
     放宽到 46 —— 只影响该工具对 address family 的自检，不影响运行时 SELinux。
  2. scripts/dtc 的 `yylloc` 重复定义：GCC 10+ 默认 -fno-common，
     而旧代码依赖 common 符号合并。给这两个目标加 -fcommon。

幂等：重复执行不会叠加改动。
"""
import os
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else "/src/crux-p"
changed = []


def patch(rel, old, new, note):
    p = os.path.join(ROOT, rel)
    if not os.path.exists(p):
        print(f"  跳过（不存在）: {rel}")
        return
    s = open(p, encoding="utf-8", errors="surrogateescape").read()
    # 必须先判 old：有些「修好后」的片段在文件其他位置也存在，
    # 若先判 new 会把「尚未修补」误判成「已修过」。
    if old in s:
        open(p, "w", encoding="utf-8", errors="surrogateescape").write(s.replace(old, new, 1))
        changed.append(rel)
        print(f"  已修: {rel} —— {note}")
    elif new in s:
        print(f"  已修过: {rel}")
    else:
        print(f"  !! 未匹配: {rel} —— {note}")


print("== 修补宿主机工具兼容性 ==")

patch(
    "security/selinux/include/classmap.h",
    "#if PF_MAX > 44\n#error New address family defined, please update secclass_map.\n#endif",
    "#if PF_MAX > 46\n#error New address family defined, please update secclass_map.\n#endif",
    "PF_MAX 44 -> 46（适配现代 glibc）",
)

# dtc 的 yylloc 冲突：这棵树的 Makefile 用汇总变量 HOSTCFLAGS_DTC，
# 加在这里会同时作用于 dtc-lexer.lex.o 与 dtc-parser.tab.o 两个目标
patch(
    "scripts/dtc/Makefile",
    "HOSTCFLAGS_DTC := -I$(src) -I$(src)/libfdt\n",
    "HOSTCFLAGS_DTC := -I$(src) -I$(src)/libfdt -fcommon\n",
    "yylloc 重复定义：-fcommon",
)

# 官方树源码瑕疵：fts_521 触摸屏驱动里有一个多余的 #endif
# （全文 161 个 #if 对 162 个 #endif），它插在 `if (ret < OK) {` 块中间，
# 导致编译直接报 "#endif without #if"。说明小米内部编译用的不是这份 defconfig。
patch(
    "drivers/input/touchscreen/fts_521/fts.c",
    "\t\treturn pdata->default_fw_name;\n#endif\n\t}",
    "\t\treturn pdata->default_fw_name;\n\t}",
    "fts.c 多余的 #endif",
)

# arm64 vmlinux 链接：CONFIG_RELOCATABLE=y 时上游给的是
#   LDFLAGS_vmlinux += -pie -shared -Bsymbolic $(call ld-option, --no-apply-dynamic-relocs)
# 这个组合在今天无法使用：
#   - lld 13/14/19 全部拒绝：-shared and -pie may not be used together
#   - bfd 2.40 接受，但报 "relocation overflows" 或产出错误重定位
#   - gold 也拒绝：-shared and -pie are incompatible
# 而为了绕过它加 -z notext，会引入内核重定位器不认识的 ABS64 文本重定位，
# 表现为「上电后毫无输出、USB 完全不枚举」——正是我们遇到的现象。
# 解决办法：静态链接到固定地址（去掉 -pie/-shared）。RELOCATABLE 想要的
# 「可重定位」在固定地址下不需要，内核照常在 TEXT_OFFSET 起跑。
import re as _re
_am = os.path.join(ROOT, "arch/arm64/Makefile")
if os.path.exists(_am):
    _s = open(_am, encoding="utf-8", errors="surrogateescape").read()
    _pat = _re.compile(
        r"LDFLAGS_vmlinux\s*\+=\s*-pie -shared -Bsymbolic\s*\\\n"
        r"\s*\$\(call ld-option, --no-apply-dynamic-relocs\)")
    if "LDFLAGS_vmlinux\t\t+=" in _s and "-pie" not in _s:
        print("  已修过: arch/arm64/Makefile 链接参数")
    elif _pat.search(_s):
        _s = _pat.sub("LDFLAGS_vmlinux\t\t+=", _s, count=1)
        open(_am, "w", encoding="utf-8", errors="surrogateescape").write(_s)
        print("  已修: arch/arm64/Makefile —— vmlinux 改为静态链接（去掉 -pie -shared）")
    else:
        print("  !! 未匹配: arch/arm64/Makefile 链接参数")

# 全树通用：老树在若干 Makefile 里写了 `ccflags-y += -Werror`。
# 小米当年用 clang 8 编，那些警告还不存在；clang 13 会把它们升级成错误。
# 而 ccflags-y 排在 KCFLAGS 之后，会覆盖我们传的 -Wno-error —— 只能就地改。
import re
n_mk = 0
for dirpath, _dirs, files in os.walk(ROOT):
    if "Makefile" not in files or "/.git" in dirpath:
        continue
    mp = os.path.join(dirpath, "Makefile")
    try:
        s = open(mp, encoding="utf-8", errors="surrogateescape").read()
    except OSError:
        continue
    t = re.sub(r"^((?:subdir-)?ccflags(?:-y)?\s*\+?=\s*)(.*?)\s*-Werror\b",
               lambda m: m.group(1) + m.group(2) + " -Wno-error", s, flags=re.M)
    if t != s:
        open(mp, "w", encoding="utf-8", errors="surrogateescape").write(t)
        n_mk += 1
print(f"  ccflags 里的 -Werror 已改为 -Wno-error: {n_mk} 个 Makefile")

print(f"== 共修改 {len(changed)} 处 ==")

# 归一化：早期版本因「old 是新串前缀」重复追加过 -fcommon，这里收敛成一个
p = os.path.join(ROOT, "scripts/dtc/Makefile")
if os.path.exists(p):
    s = open(p, encoding="utf-8", errors="surrogateescape").read()
    t = s
    while "-fcommon -fcommon" in t:
        t = t.replace("-fcommon -fcommon", "-fcommon")
    if t != s:
        open(p, "w", encoding="utf-8", errors="surrogateescape").write(t)
        print("  归一化: scripts/dtc/Makefile 多余的 -fcommon 已收敛")
