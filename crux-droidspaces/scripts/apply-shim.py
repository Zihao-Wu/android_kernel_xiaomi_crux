#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
apply-shim.py —— 给 4.14 内核树注入 __has_attribute 兼容垫片

背景：
  crux v3.1.1 的 arch/arm64/kernel/vdso32/ 相关代码在预处理阶段使用了
  `#if __has_attribute(xxx)`。GCC 对未定义的 `__has_attribute` 运算符会直接
  报 `missing binary operator before token "("`，即使该分支最终不会被采用。
  这与包含它的头文件是否被真正编译无关 —— 预处理阶段就会炸。

做法：
  在 include/linux/compiler_types.h 的 include guard 之后注入兜底定义。
  该头文件几乎被所有翻译单元引入，且位于 vdso32 的包含链上游。

幂等：
  用固定 marker 判断，重复执行不会重复注入。
"""

import os
import sys

MARKER = "CRUX_DROIDSPACES_HAS_ATTRIBUTE_SHIM"

SHIM = """
/*
 * %s
 * crux-droidspaces: __has_attribute 兜底
 * 4.14 + 老 GCC 的 vdso32 预处理环境未定义该运算符，会导致
 *   error: missing binary operator before token "("
 * 这里给出退化定义，让 __has_attribute(x) 恒为 0（即"不支持"），
 * 走 !__has_attribute 分支，行为保守且可编译。
 */
#ifndef __has_attribute
# define __has_attribute(x) 0
#endif
""" % MARKER

# 优先锚点：compiler_types.h 的 include guard 宏
PRIMARY_ANCHORS = [
    "#define __LINUX_COMPILER_TYPES_H",
    "#define _LINUX_COMPILER_TYPES_H",
]

# 次选锚点：文件里第一个 #ifndef 之后的 _LINUX_COMPILER_H 守卫
FALLBACK_ANCHOR = "#ifndef __LINUX_COMPILER_H"


def find_header(src_root):
    for rel in (
        "include/linux/compiler_types.h",
        "include/linux/compiler.h",
        "include/linux/compiler-gcc.h",
    ):
        p = os.path.join(src_root, rel)
        if os.path.isfile(p):
            return p
    return None


def main():
    if len(sys.argv) < 2:
        sys.stderr.write("用法: apply-shim.py <内核源码根目录>\n")
        return 2

    src_root = sys.argv[1]
    header = find_header(src_root)
    if not header:
        sys.stderr.write("!! 未找到 compiler_types.h / compiler.h，跳过垫片\n")
        return 1

    with open(header, "r", encoding="utf-8", errors="surrogateescape") as f:
        text = f.read()

    if MARKER in text:
        print("  垫片已存在，跳过: %s" % os.path.relpath(header, src_root))
        return 0

    lines = text.split("\n")
    insert_at = None

    for anchor in PRIMARY_ANCHORS:
        for i, line in enumerate(lines):
            if line.strip() == anchor:
                insert_at = i + 1
                break
        if insert_at is not None:
            break

    if insert_at is None:
        for i, line in enumerate(lines):
            if line.strip() == FALLBACK_ANCHOR:
                insert_at = i + 1
                break

    if insert_at is None:
        # 最后兜底：插到文件开头
        insert_at = 0
        sys.stderr.write("   !! 未匹配到锚点，垫片插到文件头部\n")

    lines[insert_at:insert_at] = SHIM.split("\n")

    with open(header, "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write("\n".join(lines))

    print("  已注入 __has_attribute 垫片: %s (第 %d 行)"
          % (os.path.relpath(header, src_root), insert_at + 1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
