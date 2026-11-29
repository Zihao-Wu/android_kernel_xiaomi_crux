#!/usr/bin/env python3
"""
让自编内核接受原厂 vendor 预编译模块（.ko）。

问题：原厂 .ko 用原厂密钥签名 + vermagic=4.14.180-perf+；
自编内核密钥不同且 MODULE_SIG_FORCE=y，且版本 4.14.357-perf，
导致 insmod 报 "Required key not available" / "version magic should be"。

本补丁在 kernel/module.c 上做两处最小改动（幂等）：
  1. module_sig_check(): 忽略签名验证失败（等效关掉 MODULE_SIG_FORCE）
  2. check_modinfo():    忽略 vermagic 字符串不匹配

只影响模块加载的准入检查，不改变模块执行逻辑。
"""
import sys, re, pathlib

TREE = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path("/src/v3")
f = TREE / "kernel/module.c"
s = f.read_text()
orig = s
changes = []

# --- Patch 1: 签名强制 ---
# 原: if (err == -ENOKEY && !sig_enforce) \n\t\terr = 0;
pat1 = re.compile(r"if \(err == -ENOKEY && !sig_enforce\)\s*\n\s*err = 0;")
if pat1.search(s):
    s = pat1.sub("if (err) err = 0; /* PATCH: accept vendor .ko (unsigned/wrong key) */", s, count=1)
    changes.append("sig_check: ignore -ENOKEY / wrong key")
elif "accept vendor .ko (unsigned/wrong key)" in s:
    changes.append("sig_check: already patched")
else:
    print("!! sig_check patch point NOT FOUND — manual check needed")

# --- Patch 2: vermagic ---
# 原: } else if (!same_magic(modmagic, vermagic, info->index.vers)) {
pat2 = re.compile(r"\} else if \(!same_magic\(modmagic, vermagic, info->index\.vers\)\) \{")
if pat2.search(s):
    s = pat2.sub("} else if (0 && !same_magic(modmagic, vermagic, info->index.vers)) { /* PATCH: skip vermagic */", s, count=1)
    changes.append("vermagic: skip same_magic check")
elif "PATCH: skip vermagic" in s:
    changes.append("vermagic: already patched")
else:
    print("!! vermagic patch point NOT FOUND — manual check needed")

if s != orig:
    f.write_text(s)

for c in changes:
    print("  ", c)
print("module.c patch done:", f)
