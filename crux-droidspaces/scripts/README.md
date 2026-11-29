# crux-droidspaces 构建脚本

**1. 构建。** 把 crux 内核源码解压到 `kernel/android_kernel_xiaomi_crux-v3.1.1/`，确认镜像 `crux-kbuild:bookworm` 已存在，然后 `./scripts/build-kernel.sh`（用原厂 defconfig 起步则加 `DEFCONFIG=crux_stock_defconfig`）。脚本会生成 defconfig → 合并 `droidspaces.config` → 打 `patches/*.patch` → 在容器里 `make Image.gz`，日志写 `logs/build-HHMM.log`。**验收：** 末尾打印的内核版本非 `unknown`，`ls -lh out/Image.gz` 有几百 MB 级以内的合理体积，且关键配置里 `CONFIG_PID_NS=y`、`CONFIG_IPC_NS=y`、`CONFIG_NET_NS=y`、`CONFIG_OVERLAY_FS=y`、`CONFIG_DEVTMPFS_MOUNT` 未启用；若某项显示"未出现"，就是被 Kconfig 依赖挡掉了，需要回去看 `out/.config` 与对应 Kconfig 的 `depends on`。

**2. 打包。** 首选路径 A：`./scripts/pack-boot.sh a`，把 `Image.gz` 塞进 AnyKernel3 模板打成 zip，在 TWRP 或 Magisk 里刷入——它只替换现有 boot 里的 kernel，ramdisk（含 Magisk 修补）与 cmdline 原样保留，出问题刷回原厂 boot 即恢复。路径 B（`./scripts/pack-boot.sh b`）只打印命令清单：解原厂 `boot.img`、替换 kernel、按解包时打印的 base/offset/pagesize/header_version 重打包，风险更高但产物能用 `fastboot boot` 试引导。**验收：** 路径 A 的 zip 能被 TWRP 正常识别且 `anykernel.sh` 中 `device.name1=crux`；路径 B 的 `boot-*.img` 体积与原型接近、并被再次解包后核对 kernel 段哈希一致。

**3. 试引导 → 落盘。** 先 `fastboot boot out/boot-crux-droidspaces.img` 临时引导（不写分区，重启即还原），进系统后验收 `uname -a` 显示新版本、`ls /proc/self/ns` 有 ipc/net/pid/user/uts、`dmesg` 无新增 panic；全部通过再 `fastboot flash boot` 落盘。任何异常都执行 `fastboot flash boot` 回刷 `firmware/` 线刷包解出的 `images/boot.img`。两个无法自动化的前提：bootloader 必须已解锁，以及修改后的 boot 在 Android 10 上可能触发 AVB/verity 校验失败，动手前先确保有可用的完整线刷包能救砖。
