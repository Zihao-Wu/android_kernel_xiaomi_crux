#!/usr/bin/env python3
"""
patch-skip-initramfs.py — 把内核里的 "skip_initramfs" 常量改成 "want_initramfs"

原因：crux 是 legacy SAR（boot.img ramdisk_size=0），aboot 启动时会往 cmdline
追加 skip_initramfs，让内核忽略 ramdisk 并直接去挂 system 当 root。
一旦我们给 boot.img 塞了 ramdisk（调试用 / Magisk），必须让内核认不出这个参数，
否则 ramdisk 会被跳过，等于白塞。

两个字符串等长（14 字节 + NUL），原地替换，长度不变。

用法： ./scripts/patch-skip-initramfs.py <输入Image> <输出Image>
"""
import re
import sys

OLD = b"skip_initramfs\x00"
NEW = b"want_initramfs\x00"
assert len(OLD) == len(NEW)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, dst = sys.argv[1], sys.argv[2]
    b = open(src, "rb").read()
    n_old = b.count(OLD)
    n_new = b.count(NEW)
    print(f"输入 {src}: {len(b)}B  skip_initramfs={n_old}  want_initramfs={n_new}")
    if n_old != 1:
        sys.exit(f"错误：期望 skip_initramfs 恰好 1 处，实际 {n_old}"    )
    out = b.replace(OLD, NEW)
    assert out.count(OLD) == 0 and out.count(NEW) == n_new + 1
    open(dst, "wb").write(out)
    print(f"输出 {dst}: 长度不变={len(out)==len(b)}  替换 1 处")


if __name__ == "__main__":
    main()
