#!/usr/bin/env bash
# One-click Debian 12 setup for this repository's ShadowsocksR many-user server.
# Run from a fresh Debian 12 host as root:
#   bash <(curl -fsSL https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh)
# Review this script before running it on production systems.

set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive

REPO_URL="${SSR_REPO_URL:-https://github.com/hz-zxwl/shadowsocksr.git}"
BRANCH="${SSR_BRANCH:-debian12-oneclick-installer}"
INSTALL_DIR="${SSR_DIR:-/usr/local/shadowsocksr}"
SERVICE_FILE="/etc/init.d/ssrmu"
BACKUP_DIR="/root/ssr-install-backups/$(date +%Y%m%d-%H%M%S)"

log() { printf '\n[%s] %s\n' "$(date '+%F %T')" "$*"; }
fail() { echo "错误：$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "请使用 root 运行。"
. /etc/os-release
[[ "${ID:-}" == "debian" && "${VERSION_ID:-}" == "12" ]] || fail "此安装脚本仅支持 Debian 12；检测到 ${PRETTY_NAME:-unknown}。"

if [[ -e "$INSTALL_DIR" ]]; then
  fail "$INSTALL_DIR 已存在。为保护已有 SSR 和 mudb.json，脚本不会覆盖现有安装。请先备份并手动处理，或使用全新服务器。"
fi

log "更新 apt 并安装基础依赖"
apt-get update
apt-get install -y --no-install-recommends git ca-certificates curl python3 python3-venv python3-dev build-essential libssl-dev libffi-dev openssl

PYTHON_BIN="$(command -v python3)"
PYTHON_VERSION="$("$PYTHON_BIN" -c 'import sys; print(".".join(map(str, sys.version_info[:2])))')"
log "使用 Python $PYTHON_VERSION"

log "克隆 SSR 仓库：$BRANCH"
install -d -m 0755 "$(dirname "$INSTALL_DIR")"
git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$INSTALL_DIR"

log "检查 OpenSSL Legacy Provider"
OPENSSL_VERSION="$(openssl version)"
[[ "$OPENSSL_VERSION" == OpenSSL\ 3.* ]] || fail "预期 OpenSSL 3，实际：$OPENSSL_VERSION"
MODULES_DIR="$(openssl version -m | sed -n 's/^MODULESDIR: "\(.*\)"$/\1/p')"
[[ -n "$MODULES_DIR" && -f "$MODULES_DIR/legacy.so" ]] || fail "没有找到 $MODULES_DIR/legacy.so"

log "创建 SSR 专用 OpenSSL Provider 配置"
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

log "创建 Python 虚拟环境并安装项目依赖"
"$PYTHON_BIN" -m venv "$INSTALL_DIR/.venv"
"$INSTALL_DIR/.venv/bin/python" -m pip install --upgrade pip setuptools wheel
if [[ -f "$INSTALL_DIR/requirements.txt" ]]; then
  "$INSTALL_DIR/.venv/bin/python" -m pip install -r "$INSTALL_DIR/requirements.txt"
fi

log "验证 RC4 与 AES 初始化"
(
  cd "$INSTALL_DIR"
  OPENSSL_CONF="$INSTALL_DIR/openssl-legacy.cnf" "$INSTALL_DIR/.venv/bin/python" - <<'PY'
from shadowsocks import encrypt
for method in ("rc4", "aes-128-cbc"):
    encrypt.try_cipher(b"ssr-debian12-preflight-test", method)
    print("OK:", method)
PY
)

log "检查并准备 SSR 多用户启动脚本"
[[ -f "$INSTALL_DIR/server.py" ]] || fail "仓库中找不到 server.py。"
[[ -f "$INSTALL_DIR/mudb.json" ]] || fail "仓库中找不到 mudb.json 模板。"
[[ -f "$INSTALL_DIR/initcfg.sh" ]] && (cd "$INSTALL_DIR" && bash initcfg.sh)

# If the repository's init script is not present, create a minimal SysV-compatible
# wrapper for the server.py a command used by this deployment.
cat > "$SERVICE_FILE" <<EOF
#!/usr/bin/env bash
### BEGIN INIT INFO
# Provides:          ShadowsocksR
# Required-Start:    \$network \$local_fs \$remote_fs
# Required-Stop:     \$network \$local_fs \$remote_fs
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: ShadowsocksR many-user server
### END INIT INFO
SSR_DIR="$INSTALL_DIR"
PYTHON="$INSTALL_DIR/.venv/bin/python"
PIDFILE="/run/ssrmu.pid"
LOGFILE="$INSTALL_DIR/ssserver.log"
OPENSSL_CONF="$INSTALL_DIR/openssl-legacy.cnf"

start() {
  if pgrep -f "$INSTALL_DIR/server.py a" >/dev/null 2>&1; then
    echo "SSR 已在运行"
    return 0
  fi
  cd "$INSTALL_DIR"
  ulimit -n 512000 || true
  OPENSSL_CONF="$OPENSSL_CONF" nohup "$PYTHON" "$INSTALL_DIR/server.py" a >> "$LOGFILE" 2>&1 &
  echo $! > "$PIDFILE"
  sleep 2
  pgrep -f "$INSTALL_DIR/server.py a" >/dev/null || { echo "SSR 启动失败，请查看 $LOGFILE" >&2; return 1; }
  echo "SSR 启动成功"
}
stop() {
  pkill -TERM -f "$INSTALL_DIR/server.py a" || true
  rm -f "$PIDFILE"
  echo "已发送 SSR 停止信号"
}
status() {
  pgrep -af "$INSTALL_DIR/server.py a" || true
}
case "${1:-}" in
  start) start ;;
  stop) stop ;;
  restart|force-reload) stop; sleep 1; start ;;
  status) status ;;
  *) echo "用法：$0 {start|stop|restart|status}"; exit 2 ;;
esac
EOF
chmod 0755 "$SERVICE_FILE"

log "设置开机启动"
if command -v update-rc.d >/dev/null 2>&1; then
  update-rc.d ssrmu defaults
fi

log "安装完成；不会自动启动服务，先检查数据文件再手动启动"
echo
echo "安装目录：$INSTALL_DIR"
echo "Python：$INSTALL_DIR/.venv/bin/python"
echo "OpenSSL 配置：$INSTALL_DIR/openssl-legacy.cnf"
echo "启动脚本：$SERVICE_FILE"
echo "用户数据库：$INSTALL_DIR/mudb.json"
echo
echo "检查 mudb.json：python3 -m json.tool $INSTALL_DIR/mudb.json >/dev/null"
echo "启动 SSR：$SERVICE_FILE start"
echo "查看日志：tail -f $INSTALL_DIR/ssserver.log"
echo
echo "重要：请先确认 mudb.json 内容和权限。新装的默认用户数据库不会包含旧服务器用户。"
