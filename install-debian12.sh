#!/usr/bin/env bash
# Fresh Debian 12 installer: SSR many-user + OpenSSL 3 Legacy Provider + Web Panel.
# Review before running. Run as root on a clean server only.

set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive

REPO_URL="${SSR_REPO_URL:-https://github.com/hz-zxwl/shadowsocksr.git}"
BRANCH="${SSR_BRANCH:-debian12-oneclick-installer}"
INSTALL_DIR="${SSR_DIR:-/usr/local/shadowsocksr}"
SERVICE_FILE="/etc/init.d/ssrmu"

log() { printf '\n[%s] %s\n' "$(date '+%F %T')" "$*"; }
fail() { echo "错误：$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "请使用 root 运行。"
. /etc/os-release
[[ "${ID:-}" == "debian" && "${VERSION_ID:-}" == "12" ]] || fail "仅支持 Debian 12；当前系统：${PRETTY_NAME:-unknown}。"
[[ ! -e "$INSTALL_DIR" ]] || fail "$INSTALL_DIR 已存在。为保护已有 SSR 和 mudb.json，拒绝覆盖。请使用全新服务器。"
[[ ! -e /etc/ssr-panel.env ]] || fail "/etc/ssr-panel.env 已存在，检测到已有面板配置；为避免覆盖，停止安装。"

log "安装系统依赖"
apt-get update
apt-get install -y --no-install-recommends \
  git ca-certificates curl openssl python3 python3-venv python3-pip \
  python3-dev build-essential libssl-dev libffi-dev init-system-helpers

PYTHON_BIN="$(command -v python3)"
PYTHON_VERSION="$("$PYTHON_BIN" -c 'import sys; print(".".join(map(str, sys.version_info[:2])))')"
log "Python 版本：$PYTHON_VERSION"

log "下载 SSR 核心和 Web 管理面板"
install -d -m 0755 "$(dirname "$INSTALL_DIR")"
git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
[[ -f "$INSTALL_DIR/server.py" ]] || fail "仓库中没有 server.py。"
[[ -f "$INSTALL_DIR/mudb.json" ]] || fail "仓库中没有 mudb.json。"
[[ -f "$INSTALL_DIR/webpanel/install.sh" ]] || fail "仓库中没有 webpanel/install.sh。"
[[ -f "$INSTALL_DIR/webpanel/app.py" ]] || fail "仓库中没有 webpanel/app.py。"

log "检查 OpenSSL 3 Legacy Provider"
OPENSSL_VERSION="$(openssl version)"
[[ "$OPENSSL_VERSION" == OpenSSL\ 3.* ]] || fail "预期 OpenSSL 3，实际：$OPENSSL_VERSION"
MODULES_DIR="$(openssl version -m | sed -n 's/^MODULESDIR: "\(.*\)"$/\1/p')"
[[ -n "$MODULES_DIR" && -f "$MODULES_DIR/legacy.so" ]] || fail "未找到 OpenSSL Legacy Provider：$MODULES_DIR/legacy.so"

log "创建仅供 SSR 进程使用的 OpenSSL 配置"
cat > "$INSTALL_DIR/openssl-legacy.cnf" <<'EOF'
openssl_conf = openssl_init

[openssl_init]
providers = provider_sect

[provider_sect]
default = default_sect
legacy = legacy_sect

[default_sect]
activate = 1

[legacy_sect]
activate = 1
EOF
chmod 0644 "$INSTALL_DIR/openssl-legacy.cnf"

log "验证 SSR 加密初始化（RC4 和 AES）"
(
  cd "$INSTALL_DIR"
  OPENSSL_CONF="$INSTALL_DIR/openssl-legacy.cnf" "$PYTHON_BIN" - <<'PY'
from shadowsocks import encrypt
for method in ("rc4", "aes-128-cbc"):
    encrypt.try_cipher(b"ssr-debian12-preflight-test", method)
    print("OK:", method)
PY
)

log "创建 SSR 服务控制脚本"
cat > "$SERVICE_FILE" <<EOF
#!/usr/bin/env bash
### BEGIN INIT INFO
# Provides:          ssrmu
# Required-Start:    \$network \$remote_fs
# Required-Stop:     \$network \$remote_fs
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: ShadowsocksR many-user server
### END INIT INFO

SSR_DIR="$INSTALL_DIR"
PYTHON="$PYTHON_BIN"
PIDFILE="/run/ssrmu.pid"
LOGFILE="$INSTALL_DIR/ssserver.log"
OPENSSL_CONF_FILE="$INSTALL_DIR/openssl-legacy.cnf"

start() {
  if start-stop-daemon --status --pidfile "$PIDFILE" >/dev/null 2>&1; then
    echo "SSR 已在运行"
    return 0
  fi
  cd "$SSR_DIR"
  ulimit -n 512000 || true
  OPENSSL_CONF="$OPENSSL_CONF_FILE" start-stop-daemon --start --background --make-pidfile \
    --pidfile "$PIDFILE" --chdir "$SSR_DIR" --startas "$PYTHON" -- "$SSR_DIR/server.py" a \
    >> "$LOGFILE" 2>&1
  sleep 2
  if start-stop-daemon --status --pidfile "$PIDFILE" >/dev/null 2>&1; then
    echo "SSR 启动成功"
  else
    rm -f "$PIDFILE"
    echo "SSR 启动失败，请检查 $LOGFILE" >&2
    return 1
  fi
}

stop() {
  if start-stop-daemon --status --pidfile "$PIDFILE" >/dev/null 2>&1; then
    start-stop-daemon --stop --retry=TERM/20/KILL/5 --pidfile "$PIDFILE"
  fi
  rm -f "$PIDFILE"
  echo "SSR 已停止"
}

status() {
  if start-stop-daemon --status --pidfile "$PIDFILE" >/dev/null 2>&1; then
    echo "SSR 正在运行（PID $(cat "$PIDFILE")）"
    return 0
  fi
  echo "SSR 未运行"
  return 3
}

case "${1:-}" in
  start) start ;;
  stop) stop ;;
  restart|force-reload) stop; start ;;
  status) status ;;
  *) echo "用法：$0 {start|stop|restart|status}"; exit 2 ;;
esac
EOF
chmod 0755 "$SERVICE_FILE"

log "配置 SSR 开机启动"
update-rc.d ssrmu defaults

log "首次启动 SSR 服务"
"$SERVICE_FILE" start

log "安装 Web 管理面板"
echo "接下来需要交互输入面板用户名和密码。密码至少 10 位。"
bash "$INSTALL_DIR/webpanel/install.sh"

log "安装完成，检查服务状态"
"$SERVICE_FILE" status
systemctl --no-pager --full status ssr-web-panel || true
echo
echo "SSR 目录：$INSTALL_DIR"
echo "SSR 用户数据库：$INSTALL_DIR/mudb.json"
echo "SSR 日志：$INSTALL_DIR/ssserver.log"
echo "SSR 服务：$SERVICE_FILE"
echo "Web 面板：TCP 65432"
echo
echo "安全提醒：面板默认 HTTP，未加密。请立即在云安全组/防火墙中将 TCP 65432 来源限制为你自己的固定公网 IP，不要开放给 0.0.0.0/0。"
echo "新安装的 mudb.json 是空用户模板；请通过面板新增用户，或从旧服务器安全迁移备份，切勿把真实 mudb.json 上传到 GitHub。"
