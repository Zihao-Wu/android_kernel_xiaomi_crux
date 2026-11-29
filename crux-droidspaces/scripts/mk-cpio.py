#!/usr/bin/env python3
"""
mk-cpio.py — 把目录打成 newc 格式 cpio（不压缩），供内核 initramfs 使用。

用法： ./scripts/mk-cpio.py <源目录> <输出.cpio>
特点： 纯 Python 实现，不依赖 cpio 命令；按路径排序，父目录先于子项。
"""
import os
import stat
import sys

HDR = b"070701"


def mk_entry(name, mode, data, ino, nlink=1):
    namez = name.encode() + b"\x00"
    fields = [ino, mode, 0, 0, nlink, 0,
              len(data), 0, 0, 0, 0, len(namez), 0]
    head = HDR + b"".join(b"%08X" % f for f in fields)
    out = bytearray(head)
    out += namez
    out += b"\x00" * ((-len(head) - len(namez)) % 4)
    out += data
    out += b"\x00" * ((-len(data)) % 4)
    return bytes(out)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, dst = sys.argv[1], sys.argv[2]

    entries = []
    for root, dirs, files in os.walk(src):
        dirs.sort()
        for name in dirs:
            entries.append(os.path.relpath(os.path.join(root, name), src))
        for name in files:
            entries.append(os.path.relpath(os.path.join(root, name), src))
    entries.sort()

    buf = bytearray()
    ino = 1
    for rel in entries:
        p = os.path.join(src, rel)
        st = os.lstat(p)
        if stat.S_ISDIR(st.st_mode):
            mode = stat.S_IFDIR | (st.st_mode & 0o7777)
            buf += mk_entry(rel, mode, b"", ino)
        elif stat.S_ISLNK(st.st_mode):
            mode = stat.S_IFLNK | 0o777
            buf += mk_entry(rel, mode, os.readlink(p).encode(), ino)
        elif stat.S_ISREG(st.st_mode):
            mode = stat.S_IFREG | (st.st_mode & 0o7777)
            with open(p, "rb") as f:
                buf += mk_entry(rel, mode, f.read(), ino)
        else:
            continue
        ino += 1

    buf += mk_entry("TRAILER!!!", 0, b"", ino)
    # 补齐到 512 字节边界（内核对 initramfs 有对齐要求）
    buf += b"\x00" * ((-len(buf)) % 512)
    with open(dst, "wb") as f:
        f.write(buf)
    print(f"cpio 写入 {dst}: {len(buf)}B, {len(entries)} 项")


if __name__ == "__main__":
    main()
