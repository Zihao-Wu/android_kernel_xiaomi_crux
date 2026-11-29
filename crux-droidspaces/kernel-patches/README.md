# 内核改动说明

本项目**没有镜像上游 1.2 GB 的内核源码树**。内核基于上游仓库的 `v3.1.1` 分支，
我们只在本地源码树上做了最小改动。按下面步骤即可从上游复现完全相同的内核源码。

## 1. 获取上游源码

```sh
git clone --branch v3.1.1 https://github.com/nzlnice/android_kernel_xiaomi_crux.git
cd android_kernel_xiaomi_crux
```

上游是 4.14.357（OpenELA LTS）+ CAF rebase 的小米 9 Pro 5G（crux）内核。

## 2. 应用本项目的补丁

```sh
# cgroup 文件前缀补丁：Droidspaces/LXC 容器兼容必需
git apply /path/to/this-repo/kernel-patches/02.fix_restore_cgroup_file_prefix_handling.patch
```

补丁内容：在 `kernel/cgroup/cgroup.c` 的 `cgroup_add_file()` 里恢复旧版 cgroup v1 的
`subsys.file` 符号链接（`cft->ss.name + cft->name`），否则 Droidspaces 里的 LXC/Docker
容器看不到 `cpu.shares`、`memory.limit_in_bytes` 等带子系统前缀的文件。

> 上游 v3.1.1 的 `cgroup.c` 已有 `CGRP_ROOT_NOPREFIX` 条件判断，但缺少
> `kernfs_create_link(cgrp->kn, name, kn)` 这一创建链接的分支，因此必须打此补丁。
> 该文件在 `scripts/patches/` 下也有一份。

## 3. 使用真机 config

关键配置文件在 `scripts/` 目录：

| 文件 | 用途 |
|---|---|
| `config-4.14.180.real` | 从真机 `/proc/config.gz` 提取的**原始 4.14.180 配置**（12378 行，唯一可信基线） |
| `base-author.config` | 基于作者真实内核 Image 提取的配置（新基线） |
| `container-v3.config` | 最终成功开机版本 v3real 的容器增强配置（namespace/cgroup/overlayfs 等全绿） |
| `droidspaces.config` | Droidspaces 必需的 config 片段（会合并进 defconfig） |
| `wifi-module.config` | WiFi `.ko` 模块方案配置 |
| `wifi-builtin.config` | WiFi 内建方案配置（实验失败，勿用） |

**重要教训**：`firmware/stock.config`、`crux_stock_defconfig`、`crux_defconfig` 三份
配置都是残缺的（缺 F2FS/充电 IC/USB 检测等一大片子系统），不能直接当基线。
`olddefconfig` 对依赖不满足的符号是"静默不写"，不是"写成 n"，所以基线缺一项会无声地
丢掉整棵子树。详见 `docs/02-troubleshooting-log.md`。

## 4. 编译

编译环境用 Docker 镜像 `crux-kbuild:bookworm`（见 `scripts/Dockerfile`），
主入口是 `scripts/build-kernel.sh`，各阶段脚本见 `scripts/README.md`。
成功的内核版本是 `4.14.357-perf`，最终稳定 boot 是 `boot-working-v3real.img`（不在本仓库，
产物太大；按脚本可重建）。
