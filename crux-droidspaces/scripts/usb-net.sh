#!/bin/bash
# USB 反向网络共享（Mac <-> crux），基于 gnirehtet
# 设备无 SIM、WiFi 因 vendor .ko ABI 不兼容不可用，用本脚本经 adb 隧道共享 Mac 网络
# 容器必须 --net=host（NAT 模式的转发包无 UID 标记，会绕过 Android VPN 的 tun0 路由）
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GNR="$ROOT/tools/gnirehtet/gnirehtet-java"
CONTAINER_ROOTFS="/data/local/Droidspaces/Containers/debian12"
RELAY_LOG="${TMPDIR:-/tmp}/gnirehtet-relay.log"
RELAY_PORT=31416
PKG="com.genymobile.gnirehtet"
ACT="$PKG/.GnirehtetActivity"

die() { echo "[!] $*" >&2; exit 1; }
info() { echo "[+] $*"; }

case "${1:-}" in
  start)
    command -v adb >/dev/null || die "adb 不在 PATH"
    command -v java >/dev/null || die "java 不在 PATH（gnirehtet 需要 Java）"
    [ -f "$GNR/gnirehtet.jar" ] || die "gnirehtet.jar 不存在: $GNR"

    # 1) 设备在线
    adb get-state >/dev/null 2>&1 || die "设备未连接（adb 无设备）"
    info "设备: $(adb get-serialno)"

    # 2) relay（已在跑则复用）
    if lsof -nP -iTCP:${RELAY_PORT} -sTCP:LISTEN 2>/dev/null | grep -q LISTEN; then
      info "relay 已在运行（端口 ${RELAY_PORT}）"
    else
      info "启动 relay（后台）"
      nohup java -jar "$GNR/gnirehtet.jar" relay > "$RELAY_LOG" 2>&1 </dev/null &
      sleep 3
      lsof -nP -iTCP:${RELAY_PORT} -sTCP:LISTEN 2>/dev/null | grep -q LISTEN \
        || die "relay 启动失败，见 $RELAY_LOG"
      info "relay 已启动，日志: $RELAY_LOG"
    fi

    # 3) adb 端口转发
    adb reverse tcp:${RELAY_PORT} tcp:${RELAY_PORT} >/dev/null || die "adb reverse 失败"
    info "adb reverse tcp:${RELAY_PORT} 已建立"

    # 4) APK
    if ! adb shell "pm list packages | grep -q $PKG" 2>/dev/null; then
      info "安装 gnirehtet APK"
      adb install -r "$GNR/gnirehtet.apk" >/dev/null || die "APK 安装失败"
    fi

    # 5) root 拉起 VPN Service（shell 无权启动该 Activity，WRITE_SECURE_SETTINGS 无法授予）
    info "拉起 VPN 隧道"
    adb shell "su -c 'am start -a com.genymobile.gnirehtet.STOP -n $ACT'" >/dev/null 2>&1
    sleep 1
    adb shell "su -c 'am start -a com.genymobile.gnirehtet.START -n $ACT'" 2>&1 | tr -d '\r' | grep -qiE 'error|denial' \
      && die "VPN 启动被拒"
    sleep 5
    adb shell "su -c 'ip link show tun0'" 2>/dev/null | grep -q tun0 || die "tun0 未建立"

    # 6) 容器 host 网络
    if adb shell "su -c '/data/local/Droidspaces/bin/droidspaces show'" 2>/dev/null | grep -q debian12; then
      info "容器 debian12 已在运行"
    else
      info "启动 debian12 容器（--net=host）"
      adb shell "su -c '/data/local/Droidspaces/bin/droidspaces --name=debian12 --rootfs=$CONTAINER_ROOTFS --net=host --allow-sandboxing start'" 2>&1 | tr -d '\r' | tail -3
    fi

    # 7) 自检
    info "自检（宿主 curl）"
    CODE=$(adb shell 'curl -sS -m 20 -o /dev/null -w %{http_code} http://www.baidu.com 2>/dev/null' 2>/dev/null | tr -d '\r')
    [ "$CODE" = "200" ] && info "宿主网络 OK (http=$CODE)" || echo "[!] 宿主网络自检异常 (http=$CODE)"
    ;;

  stop)
    info "停止 VPN 隧道"
    adb shell "su -c 'am start -a com.genymobile.gnirehtet.STOP -n $ACT'" >/dev/null 2>&1
    info "停止容器"
    adb shell "su -c '/data/local/Droidspaces/bin/droidspaces --name=debian12 stop'" 2>&1 | tr -d '\r' | tail -2
    info "停止 relay"
    lsof -nP -iTCP:${RELAY_PORT} -sTCP:LISTEN -t 2>/dev/null | xargs -r kill
    adb reverse --remove tcp:${RELAY_PORT} >/dev/null 2>&1
    info "已停止"
    ;;

  status)
    echo "=== relay ==="
    lsof -nP -iTCP:${RELAY_PORT} -sTCP:LISTEN 2>/dev/null | tail -1 || echo "  未运行"
    echo "=== adb reverse ==="
    adb reverse --list 2>/dev/null | tr -d '\r' | grep ${RELAY_PORT} || echo "  无"
    echo "=== tun0 ==="
    adb shell "su -c 'ip addr show tun0 2>/dev/null | grep \"inet 10\"'" 2>/dev/null | tr -d '\r' || echo "  未建立"
    echo "=== 容器 ==="
    adb shell "su -c '/data/local/Droidspaces/bin/droidspaces show'" 2>&1 | tr -d '\r' | grep -E 'debian12|No containers'
    echo "=== 网络自检 ==="
    adb shell 'curl -sS -m 15 -o /dev/null -w "  baidu: http=%{http_code} time=%{time_total}s\n" http://www.baidu.com 2>&1' 2>&1 | tr -d '\r'
    ;;

  *)
    echo "用法: $0 {start|stop|status}"
    echo "  start  - 建立 USB 反向共享 + 启动容器（插好 USB 后执行）"
    echo "  stop   - 停止隧道和容器"
    echo "  status - 查看状态"
    exit 1
    ;;
esac
