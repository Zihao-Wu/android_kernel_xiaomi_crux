# android_kernel_xiaomi_crux (Yume Kernel) — crux 定制分支

小米 9 Pro 5G（代号 `crux`，SM8150）内核的定制 fork，基于
[nzlnice/android_kernel_xiaomi_crux](https://github.com/nzlnice/android_kernel_xiaomi_crux)
的 `v3.1.1`（Yume Kernel）分支。

本分支在上游基础上做了一处关键内核改动，并附带一套 **只改 boot 分区**、在此内核上跑通
Droidspaces / Docker / Linux 服务的完整实战文档。

## 本 fork 的改动

| 文件 | 改动 |
|---|---|
| `kernel/cgroup/cgroup.c` | +5 行：恢复 cgroup v1 文件前缀处理（`CGRP_ROOT_NOPREFIX` 时创建 `subsys.file` 链接），供 Droidspaces / LXC 容器识别 cgroup 文件。上游 v3.1.1 不含此补丁。 |
| `crux-droidspaces/` | 完整实战资料（脚本 / 配置 / 文档 / 内核补丁），共 91 个文件，已脱敏。 |

## 成果

- 自编译内核 `4.14.357-perf`（OpenELA LTS 4.14.357 + 真机 config），正常开机、root 可用
- 容器能力全绿：namespace、cgroup、overlayfs、seccomp
- 在 Droidspaces 的 Debian 12 容器里跑起 `dockerd`（overlay2 + host 网络）
- 常驻服务：AdGuard Home、Uptime Kuma、Homepage、Portainer、规则 httpd
- 原生 WiFi 可用：Magisk 模块 bind-mount 同树编译并签名的 `.ko`，不改内核、不走 USB 网络

## 完整文档

👉 **[crux-droidspaces/README.md](crux-droidspaces/README.md)** — 项目总览、全流程、目录结构、设计决策、风险提示

- [下载清单](crux-droidspaces/docs/01-download-list.md) — 编译/刷机需要哪些文件
- [排障记录](crux-droidspaces/docs/02-troubleshooting-log.md) — 从卡 logo 到 WiFi 修复的全部踩坑与结论
- [脚本说明](crux-droidspaces/scripts/README.md) — 编译 → 打包 → 刷机的验收标准
- [内核补丁](crux-droidspaces/kernel-patches/README.md) — cgroup 补丁的独立说明
- [服务清单](crux-droidspaces/config/SERVICES.md) — 地址、端口、账号、启动方式

## 关于上游

上游原版内核说明见根目录的 `README`（已移至 `Documentation/admin-guide/README.rst`）。
内核源码、DT、驱动均来自 Yume Kernel 项目，本 fork 仅保留一处必要的 cgroup 改动。

> 刷机有风险，操作前请备份并准备好线刷包。作者不对设备损坏负责。
