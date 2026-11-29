#!/usr/bin/env python3
import sys, re

REQ = {
 "命名空间": ["CONFIG_NAMESPACES","CONFIG_PID_NS","CONFIG_UTS_NS","CONFIG_IPC_NS","CONFIG_NET_NS","CONFIG_USER_NS"],
 "IPC":      ["CONFIG_SYSVIPC","CONFIG_POSIX_MQUEUE"],
 "CGROUP":   ["CONFIG_CGROUPS","CONFIG_CGROUP_DEVICE","CONFIG_CGROUP_PIDS","CONFIG_CGROUP_FREEZER",
              "CONFIG_MEMCG","CONFIG_CGROUP_SCHED","CONFIG_CGROUP_BPF","CONFIG_CGROUP_NET_CLASSID",
              "CONFIG_CGROUP_CPUACCT","CONFIG_CPUSETS","CONFIG_BLK_CGROUP"],
 "安全":     ["CONFIG_SECCOMP","CONFIG_SECCOMP_FILTER","CONFIG_SECURITY","CONFIG_SECURITY_SELINUX"],
 "文件系统": ["CONFIG_EXT4_FS","CONFIG_FS_ENCRYPTION","CONFIG_OVERLAY_FS","CONFIG_FUSE_FS","CONFIG_TMPFS",
              "CONFIG_DEVTMPFS","CONFIG_PROC_FS","CONFIG_SYSFS","CONFIG_BLK_DEV_LOOP","CONFIG_SQUASHFS","CONFIG_ISO9660_FS"],
 "网络":     ["CONFIG_NET","CONFIG_INET","CONFIG_IPV6","CONFIG_VETH","CONFIG_BRIDGE","CONFIG_NETFILTER",
              "CONFIG_NF_CONNTRACK","CONFIG_NF_NAT","CONFIG_IP_NF_IPTABLES","CONFIG_IP_NF_NAT",
              "CONFIG_NF_TABLES","CONFIG_PACKET","CONFIG_UNIX","CONFIG_NET_SCHED","CONFIG_NET_CLS_ACT"],
 "追踪":     ["CONFIG_KPROBES","CONFIG_FTRACE","CONFIG_FUNCTION_TRACER"],
 "其它":     ["CONFIG_BLK_DEV_DM","CONFIG_DM_CRYPT","CONFIG_MD","CONFIG_KEYS","CONFIG_MEMFD_CREATE",
              "CONFIG_ARM64","CONFIG_SMP","CONFIG_CPU_IDLE","CONFIG_PM_SLEEP"],
}

def parse(p):
    d={}
    for line in open(p, errors='replace'):
        line=line.strip()
        if not line or line.startswith('#'): 
            m=re.match(r"# (CONFIG_[A-Z0-9_]+) is not set", line)
            if m: d[m.group(1)]='n'
            continue
        m=re.match(r"(CONFIG_[A-Z0-9_]+)=(.*)", line)
        if m: d[m.group(1)]=(m.group(2).strip('"') if m.group(2) else 'y')
    return d

cfg=parse(sys.argv[1])
label=sys.argv[2] if len(sys.argv)>2 else sys.argv[1]
print(f"### {label}  ({len(cfg)} symbols)")
missing=[]; bad=[]
for grp,keys in REQ.items():
    out=[]
    for k in keys:
        v=cfg.get(k,'-')
        mark = "OK " if v not in ('-','n') else "MISS"
        if v in ('-','n'): missing.append(k)
        out.append(f"{mark} {k.replace('CONFIG_',''):26} {v}")
    print(f"\n-- {grp}")
    for o in out: print("   "+o)
print(f"\n>>> 缺失/未启用 {len(missing)} 项: {', '.join(k.replace('CONFIG_','') for k in missing)}")
