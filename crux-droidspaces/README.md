# crux-droidspaces

小米 9 Pro 5G（代号 `crux`）上，**只改 boot 分区**，用自编译内核跑起 Droidspaces / Docker / Linux 服务，
同时保留原生 WiFi 的完整记录。

## 成果

- 自编译内核 `4.14.357-perf`（OpenELA LTS 4.14.357 + 真机 config），**正常开机、root 可用**
- 容器能力全绿：namespace（pid/ipc/net/user/uts）、cgroup、overlayfs、seccomp
- 在 Droidspaces 的 Debian 12 容器里跑起 `dockerd`，overlay2 存储驱动
- 常驻服务：AdGuard Home（全屋去广告 DNS）、Uptime Kuma（监控）、Homepage（仪表盘）、Portainer（容器管理）、规则 httpd
- **原生 WiFi 可用**：用 Magisk 模块 bind-mount 同树编译并签名的 `.ko`，不改内核、不走 USB 网络
- 所有容器 `--restart unless-stopped`，重启 debian12 后自动拉起

### 运行截图

**系统参数** — MIUI 12.5 21.8.2 开发版 / Android 11 / 内核 `4.14.357-perf`：

![系统参数：Android 11 开发版与自编译内核](../assets/01-system-info.jpg)

**Droidspaces 主页** — 后端已安装、DAEMON 运行中，1 个容器正在运行：

![Droidspaces 主页：容器运行中](../assets/02-droidspaces.jpg)

## 为什么只改 boot

不动 `xbl`/`abl`/`modem`/`vendor` 等分区，风险可控：出问题只需刷回原厂 `boot.img` 即可恢复。
Magisk、Droidspaces、容器全部在 boot 之上的 userspace 里运行。

## 全流程总览

```
① 解锁 bootloader + 准备线刷包（回退用）
② 编译内核：上游源码 → 打补丁 → 合并真机 config → Docker 里 make Image.gz
③ 打包 boot：Image.gz + 原厂 ramdisk → Magisk patch → boot.img
④ fastboot boot 临时引导验证 → 成功后 fastboot flash boot 落盘
⑤ 装 Droidspaces App，下载 Debian 12 rootfs，建容器
⑥ 容器内装 dockerd（host 网络 + cgroupfs）
⑦ 用 Docker 拉起 AdGuard / Kuma / Homepage / Portainer 等服务
⑧ 修 WiFi：Magisk 模块替换 vendor .ko + 签名 + 补 wlan_mac.bin
```

每个环节的细节和踩坑见 `docs/`。

## 目录结构

```
docs/                     下载清单、完整排障记录（16k 字，含所有踩坑与结论）
scripts/                  内核编译、boot 打包、刷机、容器安装的全部脚本
  build-kernel.sh         编译主入口
  pack-boot.sh            boot 打包（AnyKernel3 / 手工两条路径）
  flash-*.sh              刷机脚本
  inner-*.sh              容器内构建脚本
  container-setup/        dockerd / compose / 自启的安装配置
  patches/                内核补丁
  config-4.14.180.real    真机原始配置（唯一可信基线）
  container-v3.config     最终成功版配置
  *.py                    cpio 打包、二进制对账、配置检查等工具
config/                   已部署服务的配置文件
  SERVICES.md             服务地址、端口、账号、启动方式
  adguardhome/            AdGuard Home 配置、规则、安装/修复脚本
  homepage/               Homepage 仪表盘配置
kernel-patches/           内核源码的增量改动说明（不镜像 1.2G 源码）
```

## 关键设计决策

| 决策 | 原因 |
|---|---|
| 用 4.14.357 树 + 真机 config | 老基线（4.14.117/4.14.83）卡 logo；真机 config 是唯一能开机且驱动齐全的基线 |
| WiFi 用 `.ko` + Magisk bind mount | 编译进内核会把 qcacld probe 提前到 initcall，缺 userspace/固件而卡 logo；`.ko` 沿用原厂 `init.target.rc` 的 insmod 时机 |
| 容器用 host 网络、`iptables=false`、`bridge=none` | Android 内核缺完整 netfilter/bridge，避免 docker0 与手机网络栈冲突 |
| `--net=host` 跑服务 | 服务直接监听手机 IP，局域网可访问，无需端口映射 |
| 不用 USB/gnirehtet 网络 | 用户要求原生 WiFi；已卸载相关服务 |

## 风险提示

- 刷机前**必须**有完整线刷包能救砖，且 bootloader 已解锁
- 修改 boot 在 Android 10/11 上可能触发 AVB/dm-verity 校验，本方案通过 Magisk 处理
- `fastboot boot` 临时引导零风险，验证通过后再 `flash` 落盘
- 刷机有风险，操作前请自行备份，作者不对设备损坏负责

## 复现

从零开始的完整步骤见 `docs/01-下载清单.md`（下载哪些文件）和 `scripts/README.md`
（编译→打包→刷机三条命令的验收标准）。内核源码只需 clone 上游 v3.1.1 分支 + 打
`kernel-patches/` 里的补丁，详见 `kernel-patches/README.md`。

所有密码、IP、设备序列号、账号已脱敏为 `<PLACEHOLDER>` / `CHANGE_ME_*`，
部署时请替换为你自己的值。
