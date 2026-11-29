# android_kernel_xiaomi_crux (Yume Kernel) — crux 定制分支

小米 9 Pro 5G（代号 `crux`，SM8150）内核的定制 fork，基于
[nzlnice/android_kernel_xiaomi_crux](https://github.com/nzlnice/android_kernel_xiaomi_crux)
的 `v3.1.1`（Yume Kernel）分支。

本分支在上游基础上做了一处关键内核改动，并附带一套 **只改 boot 分区**、在此内核上跑通
Droidspaces / Docker / Linux 服务的完整实战文档。

## 前置：先刷开发版 + Root

内核编译和 Droidspaces 的前提是设备已 root。本机实际流程是
**先刷 MIUI 21.8.2 开发版（Android 11），再用 TWRP 3.3.1 + Magisk 25.2 取得 root**
（不是直接对 Android 10 root）。完整步骤、工具（Magisk 25.2 的 magiskboot 工具集）
和下载链接见 👉 **[root/README.md](root/README.md)**。

分支版本要点：开发版 21.8.2 / Android 11 / 内核 4.14.180-perf+ / Magisk 25.2（su -V = 25200）。

![Magisk 25.2 已取得 root](assets/03-magisk-root.jpg)

*Magisk App 显示当前版本 25.2（25200），Zygisk/Ramdisk 均为否——这是手动修补 boot 后的正常状态。*

## 本 fork 的改动

| 文件 | 改动 |
|---|---|
| `kernel/cgroup/cgroup.c` | +5 行：恢复 cgroup v1 文件前缀处理（`CGRP_ROOT_NOPREFIX` 时创建 `subsys.file` 链接），供 Droidspaces / LXC 容器识别 cgroup 文件。上游 v3.1.1 不含此补丁。 |
| `crux-droidspaces/` | 完整实战资料（脚本 / 配置 / 文档 / 内核补丁），共 91 个文件，已脱敏。 |
| `root/` | Root 前置流程 + Magisk 25.2 工具集 + 下载链接。 |

## 成果

- 自编译内核 `4.14.357-perf`（OpenELA LTS 4.14.357 + 真机 config），正常开机、root 可用
- 容器能力全绿：namespace、cgroup、overlayfs、seccomp
- 在 Droidspaces 的 Debian 12 容器里跑起 `dockerd`（overlay2 + host 网络）
- 常驻服务：AdGuard Home、Uptime Kuma、Homepage、Portainer、规则 httpd
- 原生 WiFi 可用：Magisk 模块 bind-mount 同树编译并签名的 `.ko`，不改内核、不走 USB 网络

### 运行截图

**系统参数** — MIUI 12.5 21.8.2 开发版 / Android 11 / 内核 `4.14.357-perf`：

![系统参数：Android 11 开发版与自编译内核](assets/01-system-info.jpg)

**Droidspaces 主页** — 后端已安装、DAEMON 运行中、1 个容器运行中：

![Droidspaces 主页：容器运行中](assets/02-droidspaces.jpg)

## 完整文档导航

- **[root/README.md](root/README.md)** — 刷开发版 + TWRP + Magisk 25.2 root 的完整流程（从这里开始）
- **[crux-droidspaces/README.md](crux-droidspaces/README.md)** — 项目总览、全流程、目录结构、设计决策、风险提示
- [下载清单](crux-droidspaces/docs/01-download-list.md) — 编译/刷机需要哪些文件
- [排障记录](crux-droidspaces/docs/02-troubleshooting-log.md) — 从卡 logo 到 WiFi 修复的全部踩坑与结论
- [脚本说明](crux-droidspaces/scripts/README.md) — 编译 → 打包 → 刷机的验收标准
- [内核补丁](crux-droidspaces/kernel-patches/README.md) — cgroup 补丁的独立说明
- [服务清单](crux-droidspaces/config/SERVICES.md) — 地址、端口、账号、启动方式

## 关于上游

上游原版内核说明见根目录的 `README`（已移至 `Documentation/admin-guide/README.rst`）。
内核源码、DT、驱动均来自 Yume Kernel 项目，本 fork 仅保留一处必要的 cgroup 改动。

> 刷机有风险，操作前请备份并准备好线刷包。作者不对设备损坏负责。
