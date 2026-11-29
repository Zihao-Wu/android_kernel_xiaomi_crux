# 进度与故障定位

> 最后更新：2026-11-28 13:30

## 零、重要更正：真正的问题不是 ICE，是**配置基线整份是残缺的**

前一版结论（「根因是 /data 解不开，补 ICE 链即可」）**方向对但落点错了**。
补了 ICE 链那次刷机仍然卡 logo，于是回头做了两件以前没做的事，结果直接推翻旧假设：

### 0.1 用二进制对账，而不是用 config 文件对账

`strings` 直接查内核 Image 里的子系统特征串（驱动编进去，它的 `of_match` 表和日志格式串就必然留在 `.rodata`）：

| 特征串 | 原厂 Image | 我们上一版 Image |
|---|---|---|
| `qcom,smb5` | 27 处 | **0** |
| `smb5-lib` | 1 处 | **0** |
| `f2fs` | 12 处 | **0** |

也就是说上一版内核**连充电 IC 驱动、F2FS、EXT4 POSIX ACL、USB 插拔检测（extcon）都没有**。
这已经不是「ICE 没开」这种局部缺失，而是大面积驱动缺失。

### 0.2 为什么大面积缺失：三份 config 没有一份是可信的

| 文件 | 行数 | 真相 |
|---|---|---|
| `firmware/stock.config`（从原厂 Image 的 `IKCFG_ST` 抽） | 6084 | 原厂内核**自身内嵌的就是一份残缺配置**：它写 `CONFIG_DEVTMPFS=n`、`CONFIG_QPNP_SMB5=n`、`CONFIG_F2FS_FS=n`，可同一份 Image 的 `.rodata` 里明明有 `qcom,smb5`。自相矛盾 → 不能当基线 |
| `arch/arm64/configs/crux_stock_defconfig` | 6182 | 和上面那份缺陷完全同型（同样 `DEVTMPFS/QPNP_SMB5/F2FS_FS/USER_NS` 全 n），是同源的残缺产物 |
| `arch/arm64/configs/crux_defconfig` | 877 | 作者的精简开发配置，缺 `*_CRUX` 充电/指纹、缺加密栈，**能启动但挂不上 /data**（脚本注释里已记录踩过这个坑） |

**唯一可信的是 `ref/author_real.config`** —— 从 `ref/Mi9pro_kernel-v3.img` 内核里抽出来的真实配置，
**12378 行**（那三份都只有 6000 行上下），且 `QPNP_SMB5=y`、`EXTCON_USB_GPIO=y`、`F2FS_FS=y`、
`EXT4_FS_POSIX_ACL=y`、`BLK_INLINE_ENCRYPTION=y` 全部为 y，与二进制特征串一致。

教训：**`olddefconfig` 对依赖不满足的符号是「静默不写」，不是「写成 n」**。
基线里少一个上层符号，下面一整棵子树会无声消失，日志里一个字都不会提。

### 0.3 本轮的修法

`scripts/base-author.config` = 作者真实配置（新基线）
`scripts/author-plus.config` = 只叠加容器必需项 + 关 `DEBUG_INFO`（编译快一倍）
`scripts/inner-build-author.sh` = 新构建脚本，配置预检 **28 项全绿**

基线换成它之后，之前所有反复折腾的坑一次性消失：

```
OK CONFIG_QPNP_SMB5      OK CONFIG_EXT4_FS_POSIX_ACL   OK CONFIG_EXTCON_USB_GPIO
OK CONFIG_BLK_INLINE_ENCRYPTION  OK CONFIG_QTI_CRYPTO_COMMON  OK CONFIG_SCSI_UFS_CRYPTO_QTI
OK CONFIG_USER_NS  OK CONFIG_PID_NS  OK CONFIG_OVERLAY_FS  OK CONFIG_CGROUP_PIDS ...
-> 不符合项: 0
```

顺带踩到的三个坑（都已写进脚本注释）：
1. `LITTLE/BIG/PRIME_CPU_MASK` 基线里不存在 → `olddefconfig` 写成空值 → 下一次 `silentoldconfig` 判 `'' invalid` 并把构建打回交互模式。必须在 `olddefconfig` **之后**再补一次。
2. `KCFLAGS="-Wno-designated-init"` 是 GCC 专用参数，clang 不认 → `cc-option` 自检编译失败 → 误报 `Cannot use CONFIG_CC_STACKPROTECTOR_STRONG`。只保留 `-Wno-error`。
3. `CONFIG_BBG`（作者的 baseband-guard）要求 `CONFIG_LSM` 里含 `baseband_guard`，否则它自己的 Makefile 直接 `abort`。与开机无关，关掉。

新增工具 `scripts/parity-check.py`：拿原厂 Image 和作者 Image 当参照，逐项对账本机内核缺了哪些子系统。

### 0.4 踩到并解决的两个硬错误

1. **`CONFIG_MACH_XIAOMI_CRUX` 是 n** —— 作者的配置里根本没有 `MACH_XIAOMI` 这一族符号
   （他那份 config 来自另一棵树 4.14.180 的快照），`olddefconfig` 补成 n，等于「没选任何一块小米板子」。
   后果之一：`drivers/usb/pd/usbpd.h` 里 `#ifdef CONFIG_MACH_XIAOMI_SM8150` 整段小米代码不参与编译，
   `policy_engine.c` 直接报 20 多个 `incomplete type 'struct usbpd_vdm_data'`。
   已在 `author-plus.config` 里显式打开 `MACH_XIAOMI / MACH_XIAOMI_SM8150 / MACH_XIAOMI_CRUX`。
2. `mpq-dmx-hw-plugin.ko` 引用未定义 `ion_alloc_dmabuf`，导致 `modules` 阶段失败。
   只影响这一个可加载模块，`Image` 已正常产出，不影响本次验证。

### 0.5 本轮产物

```
kernelrelease : 4.14.357-perf
Image         : out/Image            46954512 B  md5 b9a4c0766eacb46aae7916f85fe38e8c
boot          : out/boot-new.img     128 MiB     kernel_size=49088633
配置          : out/config-author.config
```

`scripts/parity-check.py` 结果：**23 项全部对齐**（原厂有、作者有、我们都有），
含充电 SMB5/SMB1390、extcon USB 检测、ICE 全链、F2FS、EXT4 ACL、overlayfs、cgroup、veth。

---


## 一、旧结论（保留存档）：/data 解不开

从原厂 vendor 分区里取出 `fstab.qcom`，/data 那一行是：

```
/dev/block/bootdevice/by-name/userdata  /data  ext4  \
    noatime,nosuid,nodev,barrier=1,noauto_da_alloc  \
    latemount,wait,check,fileencryption=ice,wrappedkey,quota,reservedsize=128M
```

两个参数缺一不可：

| 参数 | 含义 | 需要内核能力 |
|---|---|---|
| `fileencryption=ice` | FBE 走 ICE 硬件加密 | `SCSI_UFS_CRYPTO_QTI` + `QTI_CRYPTO_COMMON` |
| `wrappedkey` | 密钥是硬件包裹的，要 TEE 解封装 | 同上（`derive_raw_secret`） |

**上一版内核里这条链一个都没编进去。**

## 二、为什么会丢 —— 我们自己造成的一个系统性错误

昨晚把配置基线从 `crux_stock_defconfig` 换成「从原厂 Image 里 IKCFG_ST 抽出的真实 config」。
这个方向是对的（避开作者塞的 BORE/CASS/KFENCE），但**原厂 config 是 4.14.117 树的，符号名和这棵树不一致**：

| 原厂 4.14.117 符号 | 这棵树（4.14.337 + AOSP blk-crypto 回移） |
|---|---|
| `SCSI_UFS_QCOM_ICE` | `SCSI_UFS_CRYPTO` → `SCSI_UFS_CRYPTO_QTI` |
| — | `BLK_INLINE_ENCRYPTION`（新增，上层依赖） |
| — | `FS_ENCRYPTION_INLINE_CRYPT`（新增） |
| — | `QTI_CRYPTO_COMMON` / `QTI_CRYPTO_TZ`（新增） |
| `DM_DEFAULT_KEY` | 同名，但 `depends on BLK_INLINE_ENCRYPTION` |
| `PFK` / `PFK_WRAPPED_KEY_SUPPORTED` | `security/pfk` 目录被删（有替代实现，见下） |
| `EXT4_FS_ICE_ENCRYPTION` | 树里 ext4 无 ICE 代码，改由 fscrypt/blk 层统一处理 |

`olddefconfig` 遇到**不认识的符号会静默丢弃**。于是：
原厂那句 `CONFIG_SCSI_UFS_QCOM_ICE=y` 被当作陌生符号丢掉，而新名字没人提 → 也不会自动打开。

对比「原厂 y 而我们现在不是 y」共 **41 项**，与启动强相关的就是上面这几个。

**重要更正**：`PFK` 缺失不等于 wrapped key 不可用。树里
`drivers/scsi/ufs/ufshcd-crypto-qti.c:244` 声明了 `BLK_CRYPTO_FEATURE_WRAPPED_KEYS`，
密钥派生走 `crypto_qti_derive_raw_secret()`（`drivers/soc/qcom/crypto-qti-common.c:446`），
是 AOSP blk-crypto 那套，不需要被删掉的 `security/pfk`。

## 三、证据链

1. **recovery 能进界面** → 内核本体、显示、触摸、USB 都正常，问题不在内核早期
2. **boot 模式 150 秒内 adb 完全不上线** → init 连 adbd 都没启动到，卡点在 `on fs` / `on post-fs-data` 之前
3. **fstab 明确 `fileencryption=ice,wrappedkey`**
4. **/data 挂载成功但密钥解不开** → vold 卡在 `latemount,wait` → `post-fs-data` 不触发 → adbd 不启动

另有一处隐患已排除：`crypto_qti_derive_raw_secret` 在 `crypto-qti-common.h` 里有个
`static inline` 桩，**返回 0（成功）但不写 secret** —— 如果 `QTI_CRYPTO_COMMON` 没编，
会得到「派生成功但密钥全零」的最差结果。所以这一项必须显式打开。

## 四、本次修正（`scripts/fixup.config` 新增段）

```
CONFIG_BLK_INLINE_ENCRYPTION=y
CONFIG_FS_ENCRYPTION_INLINE_CRYPT=y
CONFIG_QTI_CRYPTO_COMMON=y
CONFIG_QTI_CRYPTO_TZ=y
CONFIG_SCSI_UFS_CRYPTO=y
CONFIG_SCSI_UFS_CRYPTO_QTI=y
```

配置预检全绿，且与原有项不冲突（`CRYPTO_DEV_QCOM_ICE` 的老 `ice.c` 用 `ice_*` 前缀，
新实现用 `crypto_qti_*`，无符号冲突）。

## 五、产物验证（不是看日志说成功，而是看符号表）

```
ffffff80104bb490 T keyslot_manager_create
ffffff80104bc5d8 T blk_crypto_init_key
ffffff801061b2bc T crypto_qti_derive_raw_secret
```

`crypto_qti_derive_raw_secret` 是真实的 `T`（text 段）符号 —— 如果用到了 inline 桩，
它根本不会出现在 System.map 里。Image 内也能搜到 ICE 驱动的 probe 日志串：

```
QTI Crypto %d.%d.%d device found @0x%x
ufshcd_crypto_qti_keyslot_program / _evict
```

## 六、待刷镜像

| 文件 | 内核 | ramdisk | 用途 |
|---|---|---|---|
| `out/recovery-test.img` | 4.14.357-perf **+ICE** | 原厂 14789758 | 先测，坏了不影响开机 |
| `out/boot-new.img` | 同上 | 0 | **验证 ICE 的关键一步** |
| `out/boot-droidspaces-magisk.img` | 同上 | 333420（Magisk） | 拿 root |
| `out/_deprecated/` | — | — | 失败版本留档 |

统一 `kernel_size = 44839033 = 20 + 42704912 + 2134101`，dtb 表 2134101B 与原厂逐字节相同。

操作：

```bash
./scripts/flash-part.sh recovery out/recovery-test.img    # 音量上+电源 能进 recovery
./scripts/flash-part.sh boot out/boot-new.img --expect 4.14.357
```

`flash-part.sh` 这次加了探测：卡住时如果 adb 处于 `offline`/`unauthorized` 或
「adbd 通了但 `sys.boot_completed != 1`」的半启动状态，会自动抓 getprop / ps / mount /
dmesg / pstore 到 `logs/probe-<时间>.log`，并**继续回退**。不会再像上次那样白等 150 秒。

## 七、如果还是卡 —— 退路（按成本排序）

1. **看 `logs/probe-*.log`**：如果有 dmesg，直接能看到 ICE probe 结果
   （`QTI Crypto ... device found` 有没有出现、keyslot 是否创建成功）
2. **清掉 /data 的加密**（会丢数据，这是测试机）：
   `fastboot format userdata`，让系统按内核实际能力重新加密
3. **改 vendor 的 fstab 去掉 `wrappedkey`**：需要 root 或刷改过的 vendor（未解锁 verity 前麻烦）
4. **换树**：小米官方开源内核 `MiCode/Xiaomi_Kernel_OpenSource`。
   实测该仓库**只有 `crux-p-oss`（Android 9）**，没有 crux 的 Android 10 分支。
   但同属 SM8150 平台的 **`cepheus-q-oss`（小米 9，Android 10，4.14.117）** 是完整树，
   厂商驱动（ICE / PFK / 触摸 / sdcardfs / 充电）与符号名和原厂一致。
   做法：以 `cepheus-q-oss` 为底，把 `crux-p-oss` 里的 crux 专属 dts / 充电 IC
   （`QPNP_SMB5_CRUX`、`IDT_P9220_CRUX`、`SMB1390_CHARGE_PUMP_PSY_CRUX`）/ 触摸（`NT36XXX`）
   移植过来，再只改 Droidspaces 必需的那几项 config。工作量中等但成功率最高。

## 八、boot.img 结构（实测，务必沿用）

- header v1、pagesize 4096、`ramdisk_size=0`（纯 system-as-root），`rootfs` 由 aboot 指定
- kernel 区 = `UNCOMPRESSED_IMG`(16B) + u32(Image 长度) + Image + dtb 表(2134101B)
- aboot 按 `ro.boot.dtb_idx=8` 从追加 dtb 表选条目 → dtb 区必须逐字节保留
- `magiskboot unpack/repack` 对本机 boot.img **逐字节保真**（含包装、dtb、AVB）
- `recovery.img` 与 `boot.img` 的**内核区逐字节相同**（md5 `8f48274dce009e46b485c6aef349597e`）
- `fastboot boot` 在本机**是空操作**（返回 OKAY 但实际仍从原分区启动），只能 `fastboot flash`
- 打包边界取 AVB footer 的 `original_image_size`，不能按 header 字段各自对齐相加（差一页）

## 九、31 个 vendor 模块加载不了（后续处理）

官方 ROM 的 `vendor.img` 里 `/lib/modules` 只有 31 个 `.ko`：`audio_*`(20)、
`qca_cld3_wlan`(12MB)、`exfat`、`rmnet_perf`/`rmnet_shs`、`mpq-*`、`tspp`。
**显示、触摸、USB(dwc3)、UFS 全是内置的**，不是模块。

这些 `.ko` 的 vermagic 是 `4.14.117-perf+ ... modversions`，我们编的是 `4.14.357-perf`，
且两边都开 `MODVERSIONS`（逐符号校验 CRC）→ **一个都加载不了**。
实际影响：暂时没 WiFi、没声音、没 exFAT。
拿到 root 后从同一棵树编（`techpack/audio`、`drivers/staging/qcacld-3.0` 都在）再推送即可。
`fixup.config` 已关 `MODULE_SIG_FORCE` 方便推送。

## 十、脚本

| 脚本 | 用途 |
|---|---|
| `scripts/build-kernel.sh` | 编译内核（clang + `base-stock.config` 基线；`JOBS=5`） |
| `scripts/make-images.sh` | 一次产出 `boot-new` + `recovery-test` 并做结构自检 |
| `scripts/make-boot.sh` | 内核 + Magisk 打包 |
| `scripts/flash-part.sh` | 刷 boot / recovery + 校验 + 半启动诊断 + 失败自动回退 |
| `scripts/recover.sh` | 刷回原厂，解除启动循环 |
| `scripts/pack-boot.py` | 内核替换打包（boot / recovery 双模板均逐字节自检通过） |
| `scripts/check-reqs.py` | 对照 config 检查 Droidspaces 运行前提 |
| `scripts/find-dangling.py` | 扫描「Makefile 引用了但源文件不存在」的悬空条目 |

## 十一、路线

```
1. 刷 out/boot-new.img 验证 ICE 是否解开 /data        ← 这一步是分水岭
2. 起来后刷 Magisk 版拿 root
3. 编 wifi / audio 模块推送到 /vendor/lib/modules
4. 装 Droidspaces APK，过 Requirements 检查
5. 拉 Debian 12 rootfs，起容器，跑 docker
```

若 Magisk 在 legacy SAR 上不工作，退路是把 **KernelSU 编进内核**
（需要 `CONFIG_KPROBES`，已开；且不依赖 ramdisk，对 `ramdisk_size=0` 更合适）。

---

## 十二、路线切换：改用小米官方 `crux-p-oss` 树（2026-11-28 14:30）

### 12.1 推翻「内核配置」这条路线的三个反证

| 实验 | 结果 | 结论 |
|---|---|---|
| 原厂 `boot.img` 原封不动 `fastboot boot` | **10 秒进系统** | `fastboot boot` 完全可靠，且正常应用 dtbo overlay |
| 作者内核（`ref/` 里唯一实测可用）用我们的打包器打包 | 卡 logo | **打包层无罪**，问题在内核本身 |
| 原厂内核 + 我们塞进去的 ramdisk | 正常启动 | 打包器无罪（二次确认） |

另外 `ro.boot.verifiedbootstate=orange` + `vbmeta.device_state=unlocked` →
**AVB 根本不校验**，之前所有 AVB hash 的猜测都可以删掉。

### 12.2 Magisk 镜像实测有效（重要副产物）

`out/boot-magisk-stock.img` = 原厂内核（`kernel_size=39889017` 完全一致）
+ Magisk ramdisk，`magiskboot` 只把 `skip_initramfs` 等长改成 `want_initramfs`：

```
skip_initramfs=0   want_initramfs=1   Image 仍然 37754896 B（与打补丁前逐字节相同）
```

刷入后开机正常，`/sbin` 里出现 `magisk / magiskinit / resetprop / su`，
`/proc/1/cmdline` = `/system/bin/init second_stage` → **Magiskinit 确实执行了外部 ramdisk 并顺利交棒**。
`su` 被拒只是因为从未授予超级用户（policy 问题），不是 Magisk 没工作。

**这同时证明了一件事**：我们之前 `dbg-init.sh` 写的 `/crux-dbg.log` 从未出现，
不是"内核没跑到用户态"，而是**没走 Magisk 那套正确的交棒逻辑**。

### 12.3 为什么换树

`ref/` 的第三方树是 4.14.357，而原厂是 4.14.117。它的 `config` 是从另一棵树拷来的，
`olddefconfig` 对依赖不满足的符号是**静默不写**，导致整棵子树无声消失
（`QPNP_SMB5`、`EXTCON_USB_GPIO`、`F2FS`、ICE 链全部丢失）。

小米官方仓库里 crux 只有一个分支：**`crux-p-oss` = 4.14.83（Android 9）**，没有 Android 10 的 `-q-oss`。

用官方树 + 官方 `crux_user_defconfig` 展开后与**真实原厂配置**（`/proc/config.gz`，md5 与 `firmware/stock.config` 一致）对比：

| | 官方新树 4.14.83 | 原厂 4.14.117 |
|---|---|---|
| 配置符号总数 | 4913 | 4964 |
| `=y` 项数 | 1698 | 1683 |
| 原厂有而我们没有 | — | **仅 25 项** |

那 25 项全是 `QPNP_SMB5_CRUX`、`IDT_P9220_CRUX`、`PRODUCT_CRUX` 这类
**Android 10 才引入的 `_CRUX` 后缀符号**（Android 9 树里用通用驱动名）。
**配置规模几乎完全一致** —— 与 4.14.357 那次「缺半台机器」是本质区别。

### 12.4 新路线要付出的代价：vermagic

`CONFIG_MODVERSIONS=y`，官方树是 4.14.83-perf，原厂是 4.14.117-perf+。
**31 个 vendor 模块（WiFi/音频/exfat 等）无法加载。**

但这一条可以彻底解决：**用同一棵树把模块也编出来**，推到 `/vendor/lib/modules`。
CRCs 与 vermagic 天然一致，不依赖任何"改版本号骗 vermagic"的 hack。

Android 能不能在没有这些模块的情况下开机？大概率能（4.14 legacy SAR 下绝大多数驱动是内建的），
真开不了机再补编模块。

### 12.5 新脚本

| 脚本 | 用途 |
|---|---|
| `scripts/inner-build-cruxp.sh` | 官方树 + `crux_user_defconfig` + `container-plus.config`，含 26 项容器配置预检 |
| `scripts/container-plus.config` | 只开纯软件开关：namespace / cgroup / overlayfs / veth / NAT / sysvipc / membarrier |
| `scripts/patch-cruxp.py` | 幂等修补 2018 树在现代工具链上的两处宿主机工具报错 |

`container-plus.config` 里**刻意不开 `DEVTMPFS_MOUNT`**：
Android 用 tmpfs + ueventd 管理 `/dev`，内核若抢先挂 devtmpfs 会在开机早期就把 `/dev` 换掉。

### 12.6 两个必踩的工具链坑（已修）

1. `security/selinux/include/classmap.h` 写死 `#if PF_MAX > 44`，现代 glibc `PF_MAX=46`
   → `genheaders` 直接 `#error`。放宽到 46（只影响该宿主机工具的自检）。
2. `scripts/dtc` 的 `yylloc` 重复定义：GCC 10+ 默认 `-fno-common`，
   旧代码依赖 common 符号合并。给 `dtc-lexer.lex.o` / `dtc-parser.tab.o` 加 `-fcommon`。

### 12.7 关键突破：卡死的真凶是链接参数，不是内核配置（15:55）

现象：官方 4.14.83 树 + 官方 defconfig + 仅翻容器开关，刷入后**180 秒内 adb / fastboot 全无**，
比之前几次更彻底（连 USB 都不枚举）。

排除法走到最后只剩一个变量：**我们改了 vmlinux 的链接参数**。

| 链接器 | `-pie -shared -Bsymbolic`（上游原样） |
|---|---|
| lld 13 / 14 / 19 | 全部拒绝：`-shared and -pie may not be used together` |
| bfd 2.40 | 接受，但 `relocation overflows` / `dangerous relocation` |
| gold | 拒绝：`-shared and -pie are incompatible` |
| 老 binutils(<2.31) | 唯一能干净吃下这个组合的 |

我最初的绕法是加 `-z notext`，链接确实过了，但这会让内核带上 **`ABS64` 文本重定位**。
而 arm64 的内核自重定位代码（`__relocate_kernel`）**只接受 `R_AARCH64_RELATIVE`**，
遇到其它类型直接 `Unknown rela relocation` 停摆——**上电后零输出、USB 不枚举**，症状完全吻合。

**最终解法：静态链接到固定地址**，把 `LDFLAGS_vmlinux += -pie -shared -Bsymbolic ...` 改成空。
`CONFIG_RELOCATABLE` 想要的「可重定位」在固定地址下不再需要，内核照常在 `TEXT_OFFSET` 起跑。
修改后验证：

```
vmlinux Type = EXEC      Entry = 0xffffff8008080000      动态重定位 = 0 条
Image 31,387,660 B
```

对比：带 `-z notext` 那版是 `DYN` 且含非 RELATIVE 重定位 —— 这就是它必然卡死的原因。

### 12.8 顺带纠正两个此前的错误结论

1. **`fastboot boot` 在这台机器上不可靠**。刷入 `out/boot-cruxp.img` 后设备起来了，
   但 `uname` 仍是 `4.14.117`、`/sbin` 里还有 Magisk —— 说明启动的是**已刷入的分区**，
   下载的镜像被静默忽略。之前「原厂镜像临时启动成功」因此不能作为打包器无罪的证据
   （好在「原厂内核 + 我们的 ramdisk」那次另有日志佐证）。
2. **Magisk 镜像确实有效**：`skip_initramfs`→`want_initramfs` 后
   `/proc/1/cmdline = /system/bin/init second_stage`，`/sbin` 出现 `magisk/magiskinit/su`。
   `su` 被拒只是从未授予超级用户（policy），不是 Magisk 没工作。
   MIUI 拦截了 APK 安装（`INSTALL_FAILED_USER_RESTRICTED`），需要开发者选项里打开「USB 安装」。

### 12.9 本轮新增/修改的脚本

- `scripts/container-plus.config`：追加 `# CONFIG_MODVERSIONS is not set`
  （`___kcrctab` 里的 `.long __crc_xxx` 是 32 位绝对重定位，在共享/PIE 链接下无法表达）
- `scripts/patch-cruxp.py`：新增 6 类修补 ——
  PF_MAX 自检、dtc `-fcommon`、`fts.c` 多余 `#endif`、
  全树 `ccflags -Werror → -Wno-error`（8 个 Makefile）、vmlinux 静态链接

---

## 第 13 章：A 方案成功 —— 4.14.357 + 真实 config，容器内核可用（2026-11-28 20:50）

### 结果
**自编内核首次成功开机并跑通容器能力。** 设备当前：内核 `4.14.357-perf`、Android 11、
root（Magisk 25200）、PID/IPC/UTS/NET 命名空间 + overlayfs 全部实测可用。

### 关键转折
1. 用户把设备升到 Android 11（MIUI 21.8.2），内核 `4.14.180-perf+` 且可 root —— 首次能读
   真实 `/proc/config.gz`（6189 行）和真实 cmdline。
2. cmdline 揭示启动机制：legacy SAR + 内核早期 dm-verity（`dm="..." root=/dev/dm-0`
   + `skip_initramfs`）。这解释了卡 logo 根因 —— 4.14.83 树用 `SCSI_UFS_QCOM_ICE`，
   而 4.14.180 用 `SCSI_UFS_CRYPTO_QTI`，符号对不上 → dm-0 建不出 → 零输出。
3. 换用 4.14.357 v3 树（`SCSI_UFS_CRYPTO_QTI` 已内建）+ 真实 config，一次编译成功。

### 产物与脚本
- `out/Image-v3real.bin`（39MB）、`out/boot-v3real.img`（无 root，验证用）、
  `out/boot-v3real-magisk.img`（**最终刷入**，带 Magisk）。
- `scripts/{config-4.14.180.real, container-v3.config, patch-v3.py,
  inner-build-v3real.sh, flash-v3real.sh}`。
- 回退点：`roots/boot-current-backup.img`（Android 11 + Magisk，md5 a450cb9f...）。

### 编译踩坑 6 连（详见工作日志）
pipefail 误杀 → CFS_BANDWIDTH 不存在 → RELOCATABLE bool 语义 → CPU_MASK 空值 →
BBG LSM abort → SIMTRAY 缺源码。全部在 `container-v3.config` 和 `inner-build-v3real.sh` 解决。

### 下一步
装 Droidspaces APK（Requirements 应全绿）或直接用 crun/Docker 起容器；
注意 4.14 内核必须配 systemd < 258 的镜像（Debian 12 / Ubuntu 22.04）。
