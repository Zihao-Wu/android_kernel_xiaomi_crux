# 小米 9 Pro 5G（crux）刷开发版 + Root 完整记录

在 `crux` 上从 MIUI 12.0.5（Android 10）升级到 **MIUI 12.5 开发版 21.8.2（Android 11）** 并用 **Magisk 25.2** 取得 root 的完整流程。这是后续自编内核、Droidspaces、Docker 的前置基础。

## 结果速览

| 项目 | 值 |
|---|---|
| 机型 | 小米 9 Pro 5G（crux / SM8150），A-only 单 boot/recovery 分区，非动态分区 |
| 系统 | MIUI V125 / Android 11 / 21.8.2（官方开发版最后一版，2021-08） |
| 内核 | 4.14.180-perf+（开发版自带） |
| Root | Magisk 25.2（`su -V` = 25200，magiskd 运行，`/system/bin/su -> ./magisk`） |
| Bootloader | 已解锁（`verifiedbootstate=orange`） |
| 关键前提 | **先升到开发版，再 root**；顺序不能反 |

![Magisk 25.2 已取得 root](../assets/03-magisk-root.jpg)

*Magisk App 显示当前 25.2（25200），Zygisk/Ramdisk 均为否——手动修补 boot 后的正常状态。*

> ⚠️ 刷机有风险。操作前必须备份（尤其 persist/modem 分区），并准备好能救砖的线刷包。本记录仅供个人设备参考。

## 整体顺序

```
① 解锁 Bootloader（已解锁可跳过）
② 备份关键分区（persist/modem 等，防变砖）
③ 刷入 TWRP 3.3.1
④ 在 TWRP 里卡刷 MIUI 21.8.2 开发版 ROM
⑤ 提取 ROM 里的原始 boot.img
⑥ 用 Magisk 25.2 的 magiskboot 手动修补 boot
⑦ fastboot flash boot → 重启即 root
⑧ 安装 Magisk App（可选，仅管理界面）
```

## 下载清单

大文件（固件 / TWRP / Magisk APK）不随仓库分发，用以下链接下载：

| 工具 | 用途 | 下载链接 | 备注 |
|---|---|---|---|
| MIUI 21.8.2 开发版 ROM | 卡刷底包 | https://bn.d.miui.com/21.8.2/miui_CRUX_21.8.2_eee85070c4_11.0.zip | 2.9 GB；`cdnorg.d.miui.com` 同路径亦可；bigota/hugeota 已 403。文件名是 `11.0.zip`（不是 `11.0.1.zip`） |
| TWRP 3.3.1（wzsx150） | 卡刷 ROM | https://unofficialtwrp.com/twrp-3-3-1-root-xiaomi-mi-9-pro/ | 文件名 `TWRP-3.3.1-0930-XIAOMI9PRO-CN-wzsx150-fastboot.7z`；镜像 `twrp-3.3.1.img` MD5 `9ebb99ba865e327d30186139585c30a5` |
| Magisk 25.2 APK | 提取 magiskboot 工具 | https://github.com/topjohnwu/Magisk/releases/download/v25.2/Magisk-v25.2.apk | 本仓库 `magisk-25.2/` 已附提取好的工具，可不下载 |
| Factory Image（回退用） | 救砖 | https://cdnorg.d.miui.com/V12.0.5.0.QFXCNXM/crux_images_V12.0.5.0.QFXCNXM_20201124.0000.00_10.0_cn_7bf0d6a63e.tgz | Android 10 完整线刷包，MD5 `7bf0d6a63e0e9b64641f67951309de47` |

`magisk-25.2/` 目录里是从 Magisk 25.2 APK 提取并重命名好的 boot 修补工具（`magiskboot`/`magiskinit`/`magisk64`/`magiskpolicy`/`busybox` + `boot_patch.sh`/`util_functions.sh` + `chromeos/`），可直接用。

## 详细步骤

### ① 解锁 Bootloader

设置 → 我的设备 → 全部参数 → 连点「MIUI 版本」开启开发者模式 → 设备解锁状态里绑定账号 → 官网申请解锁（通常需等待）→ 进入 fastboot 用官方解锁工具解锁。确认 `fastboot getvar unlocked` 为 `yes`、开机后 `verifiedbootstate=orange`。

### ② 备份关键分区（防变砖）

在 root 前先备份 IMEI / 射频校准相关分区，出问题可救回：

```sh
fastboot oem backup备份   # MIUI 工程模式；或进 TWRP 用 dd
# 备份这些分区：persist persistbak modemst1 modemst2 fsg mdm1m9kefsc1/2/3 secdata
```

本机备份保存在 `roots/partition_backup/`，共约 172 MB。**persist 丢了会丢 IMEI 和 Wi-Fi 校准，务必备份。**

### ③ 刷入 TWRP 3.3.1

解压 `TWRP-3.3.1-0930-XIAOMI9PRO-CN-wzsx150-fastboot.7z`，得到 `twrp-3.3.1.img`（即本仓库记录的那个镜像）：

```sh
fastboot flash recovery twrp-3.3.1.img
# crux 没有独立 recovery 分区时刷到 boot：fastboot flash boot twrp-3.3.1.img
```

**关键坑**：刷完不要靠 `fastboot boot` 引导（此机不可靠，会静默启动已刷分区）。**用物理按键进 TWRP**：关机后「音量上 + 电源」。

TWRP 3.3.1 的三个坑：
1. 强制 Digest 校验（`tw_force_digest_check`），Magisk APK 无 digest 文件无法卡刷，且 `twrp set` 关不掉 → 这就是必须手动修补 boot 的原因。
2. 不支持 Android 11 的 FBE，进去后 `/sdcard` 文件名乱码、`push` 新文件报 `Required key not available`。
3. 内置的 2019 旧版 Magisk，「Root 系统」功能会注入错误 ramdisk → **卡 logo**，绝对不要用。

### ④ TWRP 卡刷开发版 ROM

把 `miui_CRUX_21.8.2_eee85070c4_11.0.zip` 放进手机（卡刷包不要解压）：

- TWRP → 安装 → 选中该 zip → 滑动确认
- 清 cache / dalvik，**保留 data**（官方 10→11 升级无需格式化 data）
- 完成后重启进系统，确认 MIUI 12.5 / Android 11 / 21.8.2

### ⑤ 提取 ROM 里的原始 boot.img

**必须用 ROM 包里的原始 boot，不能用设备 dd（dd 需要 root，此时还没有）：**

```sh
unzip -p miui_CRUX_21.8.2_eee85070c4_11.0.zip boot.img > boot.img
```

此机 boot 是 legacy SAR：`HEADER_VER=1`、`RAMDISK_SZ=0`、`KERNEL_DTB_SZ=1995141`、`system_root_image=true`。

### ⑥ 用 Magisk 25.2 手动修补 boot

工具就在本仓库 `magisk-25.2/` 目录。修补脚本见 `scripts/patch-boot.sh`，核心流程：

```sh
cd magisk-25.2
# boot_patch.sh 自动完成：
#   1) skip_initramfs → want_initramfs（hexpatch）
#   2) dtb 去 avb
#   3) cpio 注入 magisk64.xz
KEEPVERITY=false KEEPFORCEENCRYPT=false ./boot_patch.sh ../boot.img
# 产物：new-boot.img（即 boot_magisk_v2.img）
```

> ⚠️ **最大的坑**：工具目录必须包含 `magisk64`。第一次漏了这个文件，`SKIP64` 被设成 `#`，ramdisk 没注入 magisk 二进制 → boot 能开机但**没有 su**。补齐 `magisk64` 重做才成功。本仓库的 `magisk-25.2/` 已包含全部必需文件。

### ⑦ 刷入 patched boot → 得 root

```sh
fastboot flash boot new-boot.img
fastboot reboot
```

重启后进系统验证：

```sh
adb shell su -V        # 返回 25200 即成功（daemon 响应）
```

**验证 root 的正确姿势**：
- `su -V` 返回 `25200` = 成功
- `su -c id` 报 Permission denied 是**正常的**（shell 用户还没在 Magisk App 里授权），不代表失败
- `adbd cannot run as root in production builds` 也是 Magisk 接管后的正常表现

### ⑧ 安装 Magisk App（可选）

Magisk App 只是管理界面，root 本身由 boot 里的 magiskinit 提供，不装也能用 su。MIUI 会拦 `INSTALL_FAILED_USER_RESTRICTED`，用：

```sh
adb install -r -g Magisk-v25.2.apk
# 手机上弹窗点「允许通过 USB 安装」
```

## 资产清单

| 文件 | 说明 |
|---|---|
| `magisk-25.2/` | Magisk 25.2 的 boot 修补工具集（已提取并重命名，可直接用） |
| `scripts/patch-boot.sh` | 封装好的 boot 修补脚本 |
| `README.md` | 本文档 |
| `roots/partition_backup/`（本地） | persist/modem 等 9 个分区备份，172 MB |
| `roots/boot_magisk_v2.img`（本地） | 最终刷入的已 root boot |
| `roots/boot.img`（本地） | 开发版 ROM 提取的原始 boot |

## 后续

root 完成后即可进行自编译内核 + Droidspaces + Docker 的全部工作，见仓库根目录的 `crux-droidspaces/`。
