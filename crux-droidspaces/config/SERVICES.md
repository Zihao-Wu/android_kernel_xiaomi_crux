# Crux Home Lab — 服务清单与凭据

设备：Mi 9 Pro 5G (crux) · Android 11 · 自编内核 4.14.357-perf · Droidspaces Debian 12 容器
主机 IP：<PHONE_IP>（WiFi wlan0）
宿主容器：debian12（systemd PID1，Docker 20.10.24，overlay2 / cgroupfs，bridge:none，全部容器 --network host）

## Web 服务

| 服务 | 地址 | 账号 | 密码 |
|---|---|---|---|
| AdGuard Home (DNS+Web) | http://<PHONE_IP>:3000/ | admin | CHANGE_ME_ADGUARD_PW |
| Uptime Kuma | http://<PHONE_IP>:3001/ | admin | CHANGE_ME_KUMA_PW |
| Homepage 仪表盘 | http://<PHONE_IP>:3002/ | 无需登录 | — |
| Portainer CE | http://<PHONE_IP>:9000/ | admin | CHANGE_ME_PORTAINER_PW |
| 规则文件服务 | http://<PHONE_IP>:8081/Black.txt | 无需登录 | — |
| Tailscale | 需一次性登录授权（见下） | — | — |

DNS 端口 53（UDP/TCP）。局域网其他设备把 DNS 指向 <PHONE_IP> 即可全屋去广告。

## Tailscale 一次性授权

Tailscale 容器已运行（hostname=crux-lab，host 网络 + TUN + NET_ADMIN，状态持久化在 /opt/tailscale/state）。
需要在浏览器打开下方 URL 登录你的 Tailnet 完成授权（URL 有效期有限，若过期，在 debian12 内执行
`docker exec tailscale tailscale status` 获取最新 URL）：

```
<TAILSCALE_AUTH_URL>
```

授权后验证：`docker exec tailscale tailscale status` 应显示 logged in + tailscale0 IP。

## Uptime Kuma 预置监控项（7 个）

1. 家庭路由器 192.168.3.1 — port 80
2. 本机 DNS (AdGuard) — <PHONE_IP>:53
3. AdGuard Home Web — :3000/login.html
4. Uptime Kuma 自身 — :3001/
5. 公网 HTTP (baidu) — https://www.baidu.com/
6. 公网 DNS (223.5.5.5) — port 53
7. DNS 解析检查 — www.baidu.com A 记录 / 223.5.5.5

未发现可探测的 NAS（LAN 上 192.168.3.6/.7/.9/.15/.17/.22 无常见服务端口）。
如后续接入 NAS，在 Kuma UI 里新增即可。监控项通过 SQLite 直接写入（Kuma 1.23.17 无 REST 登录 API）。

## AdGuard 登录修复记录（2026-11-29）

根因：容器内 `/opt/adguardhome/conf/AdGuardHome.yaml` 里 `users:` 的 `name` 为空字符串
（`  - name: ""`），且多次 sed 因 hash 里的 `$` 被 shell 展开而损坏。v0.107.66 用户 schema 是
`name:` + `password:`（bcrypt $2b$），不是 `username:`。
修复：用 base64 编码整份 YAML 写入容器（避开 shell `$` 展开），name=admin + 新 bcrypt hash，重启。
注意：`/control/login` 请求体字段是 `{"name":"...","password":"..."}`，不是 `username`。
成功标志：HTTP 200 + `Set-Cookie: agh_session=<32位>`。

## Homepage 配置坑

- 必须设 `HOMEPAGE_ALLOWED_HOSTS=<PHONE_IP>:3002,localhost:3002`，否则 HTTP 400。
- 服务要写进 `/app/config/services.yaml`（根目录），`services/*.yaml` 目录方式不生效——
  首次启动会自动生成默认 `services.yaml` 并优先读取它。
- 配置文件在 `config/homepage/`（Mac 本地），已推送到容器内 `/opt/homepage/config/`。

## Portainer 初始化坑（v2.45.4）

首次启动日志会打印 setup_token。创建管理员的正确端点：
`POST /api/users/admin/init` + header `X-Setup-Token: <token>` + body `{"username":"admin","password":"...","role":1}`。
（`/api/users` + token header 会 401；`/api/users/admin` PUT 也会 401。）

## 重启持久化验证

2026-11-29 执行 `droidspaces stop/start debian12` 后，6 个容器全部 `unless-stopped` 自动拉起，
3000/3001/3002/9000 全部 HTTP 200，AdGuard 登录 HTTP 200。

## 常用命令

```sh
DS=/data/local/Droidspaces/bin/droidspaces
adb shell "su -c '$DS --name=debian12 run docker ps'"
adb shell "su -c '$DS --name=debian12 run docker restart <name>'"
adb shell "su -c '$DS --name=debian12 run docker exec tailscale tailscale status'"
```
