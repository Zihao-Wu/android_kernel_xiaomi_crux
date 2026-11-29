#!/usr/bin/env python3
"""
parity-check.py —— 用二进制里的特征字符串，对账「我们的内核」与「能开机的内核」差在哪

原理：不去猜 config，直接看 Image 里有没有某个子系统的特征串。
      只要驱动被编进去，它的 of_match 表 / 日志格式串就一定会留在 .rodata 里。
      比追 Kconfig 依赖树（4.14.117 vs 4.14.357 符号改名严重）靠谱得多。

用法：
  ./scripts/parity-check.py --ref firmware/boot_stock_Image.bin \
                           --ref ref/author_Image.bin \
                           --ours out/Image
"""
import argparse
import sys

# (标签, 特征串, 缺失时的后果)
MARKERS = [
    ("充电 SMB5",        b"qcom,smb5",                    "没有电池/充电驱动，healthd 拿不到电量"),
    ("SMB5 库",          b"smb5-lib",                     "同上"),
    ("快充 SMB1390",     b"smb1390",                      "快充失效"),
    ("电量计 QNOVO5",    b"qnovo",                        "电量计失效"),
    ("USB 检测 extcon",  b"extcon-usb-gpio",              "USB 插入检测失效 → 可能完全不枚举"),
    ("UFS 加密 QTI",     b"QTI Crypto",                   "FBE/ICE 密钥派生失败 → /data 挂不上"),
    ("keyslot_manager",  b"keyslot_manager",              "inline 加密核心"),
    ("EXT4 ACL",         b"posix_acl",                    "Android 权限体系依赖"),
    ("F2FS",             b"f2fs",                         "部分分区/外部存储"),
    ("SELinux",          b"selinux",                      "Android 强制访问控制"),
    ("DM verity",        b"dm-verity",                    "system/vendor 完整性"),
    ("显示 DRM/MSM",     b"msm_drm",                      "黑屏"),
    ("触摸 NT36XXX",     b"nt36xxx",                      "触摸失效"),
    ("UFS 主机",         b"ufshcd",                       "存储不可用"),
    ("USB gadget",       b"configfs",                     "adb/文件传输"),
    ("dwc3",             b"dwc3",                         "USB 控制器"),
    ("WALT 调度",        b"walt",                         "高通调度"),
    ("binder",           b"binder",                       "Android IPC"),
    ("ashmem",           b"ashmem",                       "Android 共享内存"),
    ("lowmemorykiller",  b"lowmemorykiller",              "内存回收"),
    ("overlayfs",        b"overlay",                      "容器必需"),
    ("cgroup",           b"cgroup",                       "容器必需"),
    ("veth",             b"veth",                         "容器网络"),
]


def scan(path):
    data = open(path, "rb").read()
    return {name: (marker in data) for name, marker, _ in MARKERS}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", action="append", required=True, help="能开机的参照 Image（可多次）")
    ap.add_argument("--ours", required=True)
    a = ap.parse_args()

    refs = [(p, scan(p)) for p in a.ref]
    ours = scan(a.ours)

    w = 18
    head = f"{'子系统':<14}" + "".join(f"{p.split('/')[-1][:20]:<22}" for p, _ in refs) + "ours"
    print(head)
    print("-" * len(head))
    missing = []
    for name, _marker, impact in MARKERS:
        row = f"{name:<14}"
        any_ref = False
        for _p, r in refs:
            row += f"{'有' if r[name] else '无':<22}"
            any_ref = any_ref or r[name]
        row += "有" if ours[name] else "无"
        print(row)
        if any_ref and not ours[name]:
            missing.append((name, impact))

    print()
    if missing:
        print(f"!! 参照内核有、我们没有：{len(missing)} 项")
        for name, impact in missing:
            print(f"   - {name}: {impact}")
        sys.exit(1)
    print("全部对齐")


if __name__ == "__main__":
    main()
