# 下载清单（给 Motrix / 浏览器）

所有文件最终放这里：`<YOUR_PROJECT_DIR>/crux-droidspaces/`
建议：Motrix 里把「同时下载数」开到 8–16，小米 CDN 支持多连接。

---

## 1. 必需：官方线刷包（3.93 GB，用于提取原厂 boot.img 做回退）

```
https://cdnorg.d.miui.com/V12.0.5.0.QFXCNXM/crux_images_V12.0.5.0.QFXCNXM_20201124.0000.00_10.0_cn_7bf0d6a63e.tgz
```

- MD5：`7bf0d6a63e0e9b64641f67951309de47`
- 用途：解包出 `images/boot.img` → 编译失败时一条命令刷回原厂；也是 Magisk 打补丁的输入
- 注意：`bigota.d.miui.com` 已 403，只有 `cdnorg.d.miui.com` 和 `bn.d.miui.com` 可用
- **我这边已用单线程在下（约 1.1 MB/s）**，文件名 `firmware/crux_stock_V12.0.5.0.tgz`。
  如果 Motrix 更快，请存成别的名字（例如 `crux_stock_motrix.tgz`），避免和我的半成品互相覆盖。

## 2. 必需：crux 自定义内核源码（约 200 MB，含 crux_defconfig）

```
https://github.com/nzlnice/android_kernel_xiaomi_crux/archive/refs/heads/v3.1.1.zip
```

- 4.14.357（OpenELA LTS）+ CAF rebase，2026-11 仍在维护
- 备选（官方 Android 9 源码，较保守）：

```
https://github.com/MiCode/Xiaomi_Kernel_OpenSource/archive/refs/heads/crux-p-oss.zip
```

## 3. 必需：Droidspaces 应用（6.8 MB，v7.2.0）

```
https://github.com/ravindu644/Droidspaces-OSS/releases/download/v7.2.0/Droidspaces-universal-v7.2.0-cdadb9eb.apk
```

## 4. 必需：Magisk（获取 root 用，v31.1）

```
https://github.com/topjohnwu/Magisk/releases/download/v31.1/Magisk-v31.1.apk
```

## 5. 内核补丁（两个，很小，我直接抓）

- `01.fix_kernel_panic_in_xt_qtaguid.patch`
- `02.fix_restore cgroup file prefix handling .patch`

来源：`https://github.com/ravindu644/Droidspaces-OSS/tree/main/Documentation/resources/kernel-patches/non-GKI/`

---

## 不需要下载的

- 容器 rootfs（Debian 12 / Ubuntu 22.04）：在 Droidspaces App 内「Repository → Download」直接拉，不用 PC 端准备。
- 编译工具链：本机 Docker 镜像已构建完成（`crux-kbuild:bookworm`，arm64 + `gcc-aarch64-linux-gnu`）。

---

## 明早的顺序（不用你现在做）

1. 确认 3.93 GB 的 tgz 完整（MD5 校验）
2. 我把内核编出来 → `fastboot boot` 临时引导（不落盘、零风险）
3. 正常进系统后再考虑落盘 + Magisk
