#!/usr/bin/env bash
# Debian 12 setup for OpenSSL 3 compatibility and the SSR Web Panel.
# SSR itself must already be installed and working at /usr/local/shadowsocksr.

set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive

REPO_URL="${SSR_REPO_URL:-https://github.com/hz-zxwl/shadowsocksr.git}"
BRANCH="${SSR_BRANCH:-debian12-oneclick-installer}"
SSR_DIR="${SSR_DIR:-/usr/local/shadowsocksr}"
PANEL_SOURCE_DIR="${PANEL_SOURCE_DIR:-/opt/ssr-web-panel-src}"
OPENSSL_CONF_FILE="$SSR_DIR/openssl-legacy.cnf"
DROPIN_DIR="/etc/systemd/system/ssrmu.service.d"
DROPIN_FILE="$DROPIN_DIR/openssl-legacy.conf"

log() { printf '\n[%s] %s\n' "$(date '+%F %T')" "$*"; }
fail() { echo "错误：$*" >&2; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "请使用 root 运行。"
. /etc/os-release
[[ "${ID:-}" == "debian" && "${VERSION_ID:-}" == "12" ]] || fail "仅支持 Debian 12；当前系统：${PRETTY_NAME:-unknown}。"

[[ -d "$SSR_DIR" ]] || fail "没有找到 SSR 目录：$SSR_DIR。请先手动安装 SSR。"
[[ -f "$SSR_DIR/server.py" ]] || fail "没有找到 $SSR_DIR/server.py。请先完成 SSR 安装。"
[[ -f "$SSR_DIR/mudb.json" ]] || fail "没有找到 $SSR_DIR/mudb.json。请先完成 SSR 安装。"
[[ -x /etc/init.d/ssrmu ]] || fail "没有找到可执行的 /etc/init.d/ssrmu。请先完成 SSR 服务配置。"
[[ ! -e /etc/ssr-panel.env ]] || fail "/etc/ssr-panel.env 已存在，为保护现有面板配置而停止。"
[[ ! -e "$PANEL_SOURCE_DIR" ]] || fail "$PANEL_SOURCE_DIR 已存在。请先检查该目录，脚本不会覆盖。"

log "安装 Web 面板所需系统依赖"
apt-get update
apt-get install -y --no-install-recommends git ca-certificates openssl python3 python3-venv python3-pip python3-dev build-essential libssl-dev libffi-dev

PYTHON_BIN="$(command -v python3)"
log "检查 OpenSSL 3 Legacy Provider"
OPENSSL_VERSION="$(openssl version)"
[[ "$OPENSSL_VERSION" == OpenSSL\ 3.* ]] || fail "预期 OpenSSL 3，实际：$OPENSSL_VERSION"
MODULES_DIR="$(openssl version -m | sed -n 's/^MODULESDIR: "\(.*\)"$/\1/p')"
[[ -n "$MODULES_DIR" && -f "$MODULES_DIR/legacy.so" ]] || fail "未找到 OpenSSL Legacy Provider：$MODULES_DIR/legacy.so"

log "创建 SSR 专用 OpenSSL 兼容配置"
cat > "$OPENSSL_CONF_FILE" <<'EOF'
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
chmod 0644 "$OPENSSL_CONF_FILE"

log "验证 SSR RC4/AES 加密初始化"
(
  cd "$SSR_DIR"
  OPENSSL_CONF="$OPENSSL_CONF_FILE" "$PYTHON_BIN" - <<'PY'
from shadowsocks import encrypt
for method in ("rc4", "aes-128-cbc"):
    encrypt.try_cipher(b"ssr-debian12-preflight-test", method)
    print("OK:", method)
PY
)

log "为现有 ssrmu 服务设置 OpenSSL 环境变量"
install -d -m 0755 "$DROPIN_DIR"
cat > "$DROPIN_FILE" <<EOF
[Service]
Environment="OPENSSL_CONF=$OPENSSL_CONF_FILE"
EOF
systemctl daemon-reload
if ! systemctl cat ssrmu.service >/dev/null 2>&1; then
  fail "未能识别 systemd 的 ssrmu.service。OpenSSL 配置已写入，但未继续安装面板；请检查现有 SSR 服务。"
fi
systemctl restart ssrmu.service
sleep 2
if ! systemctl is-active --quiet ssrmu.service; then
  systemctl --no-pager --full status ssrmu.service || true
  fail "SSR 服务重启后未处于 active 状态，请先排查 SSR。"
fi

log "下载 Web 面板源码（不修改现有 SSR 文件和用户数据库）"
git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$PANEL_SOURCE_DIR"
[[ -f "$PANEL_SOURCE_DIR/webpanel/install.sh" ]] || fail "仓库中没有 webpanel/install.sh。"
[[ -f "$PANEL_SOURCE_DIR/webpanel/app.py" ]] || fail "仓库中没有 webpanel/app.py。"

log "安装 Web 管理面板"
echo "接下来需要交互输入面板用户名和密码。密码至少 10 位。"
bash "$PANEL_SOURCE_DIR/webpanel/install.sh"

log "安装完成，检查服务状态"
systemctl --no-pager --full status ssrmu.service || true
systemctl --no-pager --full status ssr-web-panel || true

echo
echo "现有 SSR 用户数据库未被替换：$SSR_DIR/mudb.json"
echo "OpenSSL 配置：$OPENSSL_CONF_FILE"
echo "systemd 环境覆盖：$DROPIN_FILE"
echo "Web 面板源码：$PANEL_SOURCE_DIR/webpanel"
echo "Web 面板：TCP 65432"
echo
echo "安全提醒：面板默认 HTTP，未加密。请在云安全组/防火墙中将 TCP 65432 来源限制为你自己的固定公网 IP，不要开放给 0.0.0.0/0。"
