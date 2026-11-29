#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
find-dangling.py —— 找出内核树里「Makefile 引用了但源文件不存在」的条目

背景：
  crux_stock_defconfig 是从 MIUI 原厂 config 移植来的，里面有些符号
  （CONFIG_SIMTRAY_STATUS 等）在本树 Kconfig 里存在、Makefile 也引用了，
  但对应的 .c 文件在打包时被裁掉了。一旦这些符号被打开，构建就会报
    No rule to make target 'xxx.o'
  而且报错位置和真凶离得很远，逐个试错代价很高。

用法：python3 find-dangling.py <内核源码根目录>
"""
import os
import re
import sys

OBJ_RE = re.compile(r"^\s*obj-\$\(CONFIG_([A-Za-z0-9_]+)\)\s*[:+]?=\s*(.+)$")


def is_composite(text, base):
    """foo.o 是否由 foo-y / foo-objs / foo-$(CONFIG_X) 拼合而成。"""
    pats = (
        base + "-y",
        base + "-objs",
        base + "-m",
        base + "-$(",
        base + "-",
    )
    for line in text.split("\n"):
        line = line.split("#")[0]
        if ":=" not in line and "+=" not in line and "=" not in line:
            continue
        lhs = line.split("=")[0].strip()
        for p in pats:
            if lhs == p or lhs.startswith(base + "-"):
                return True
    return False


def load_config(path):
    """返回 {符号: 值}，只收 y/m 的。"""
    on = set()
    with open(path, "r", errors="replace") as f:
        for line in f:
            line = line.strip()
            m = re.match(r"^CONFIG_([A-Za-z0-9_]+)=([ym])$", line)
            if m:
                on.add(m.group(1))
    return on


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    on = load_config(sys.argv[2]) if len(sys.argv) > 2 else None
    missing = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d != ".git"]
        # 跳过与 arm64 无关的架构目录，减少噪音
        rel = os.path.relpath(dirpath, root)
        if rel.startswith("arch" + os.sep) and not (
                rel.startswith("arch" + os.sep + "arm64")):
            dirnames[:] = []
            continue
        for fn in filenames:
            if fn not in ("Makefile", "Kbuild"):
                continue
            mk = os.path.join(dirpath, fn)
            try:
                with open(mk, "r", errors="replace") as f:
                    text = f.read()
            except OSError:
                continue
            for line in text.split("\n"):
                line = line.split("#")[0]
                m = OBJ_RE.match(line)
                if not m:
                    continue
                sym, objs = m.group(1), m.group(2)
                if on is not None and sym not in on:
                    continue
                for o in objs.split():
                    if not o.endswith(".o") or "$(" in o:
                        continue
                    base = o[:-2]
                    cands = [base + ext for ext in (".c", ".S", ".s")]
                    if any(os.path.exists(os.path.join(dirpath, c))
                           for c in cands):
                        continue
                    # 复合目标（drm.o 由 drm-y := ... 拼成）不算缺失
                    if is_composite(text, base):
                        continue
                    missing.append((sym, os.path.join(dirpath, o), mk))

    print("=== Makefile 引用但源文件缺失（仅当前 .config 已开启的符号）===")
    for sym, obj, mk in missing:
        print("  CONFIG_%-40s -> %s" % (sym, obj))
    print("共 %d 条" % len(missing))
    return 0


if __name__ == "__main__":
    sys.exit(main())
