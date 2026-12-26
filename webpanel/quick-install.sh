#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/hz-zxwl/shadowsocksr.git"
BRANCH="codex/web-panel-mvp"
INSTALL_DIR="/opt/ssr-web-panel"
SSR_DIR="/usr/local/shadowsocksr"
SWAP_FILE="/swapfile-ssr-web-panel"
SWAP_SIZE_MB=1024

if [[ "${EUID}" -ne 0 ]]; then
  echo "请使用 root 运行此脚本。"
  exit 1
fi
if [[ ! -f "${SSR_DIR}/mudb.json" ]]; then
  echo "错误：未找到 ${SSR_DIR}/mudb.json；请确认现有 SSR manyuser 已安装。"
  exit 1
fi
if [[ ! -x /etc/init.d/ssrmu ]]; then
  echo "错误：未找到可执行的 /etc/init.d/ssrmu。"
  exit 1
fi
if ! command -v systemctl >/dev/null 2>&1; then
  echo "错误：未检测到 systemd。此面板安装器需要 systemd。"
  exit 1
fi

. /etc/os-release
OS_ID="${ID:-unknown}"
OS_LIKE="${ID_LIKE:-}"
echo "检测到系统：${PRETTY_NAME:-${OS_ID}}"

echo "[1/6] 安装系统依赖..."
if [[ "${OS_ID}" == "debian" || "${OS_ID}" == "ubuntu" || "${OS_LIKE}" == *"debian"* ]]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y ca-certificates curl git python3 python3-venv python3-pip
elif [[ "${OS_ID}" == "centos" || "${OS_ID}" == "rhel" || "${OS_ID}" == "rocky" || "${OS_ID}" == "almalinux" || "${OS_LIKE}" == *"rhel"* ]]; then
  if command -v dnf >/dev/null 2>&1; then
    PKG_MANAGER="dnf"
  elif command -v yum >/dev/null 2>&1; then
    PKG_MANAGER="yum"
  else
    echo "错误：未找到 yum/dnf。"
    exit 1
  fi
  if [[ "${OS_ID}" == "centos" && "${VERSION_ID:-}" == 7* ]]; then
    echo "CentOS 7 已停止维护，尝试启用 EPEL 并安装 Python 3.6..."
    "${PKG_MANAGER}" install -y epel-release || true
    "${PKG_MANAGER}" install -y ca-certificates curl git python36 python36-pip
  else
    "${PKG_MANAGER}" install -y ca-certificates curl git python3 python3-pip
  fi
else
  echo "暂不支持该发行版：${OS_ID} ${OS_LIKE}"
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  if command -v python3.6 >/dev/null 2>&1; then
    ln -s "$(command -v python3.6)" /usr/local/bin/python3
  else
    echo "错误：安装依赖后仍未找到 Python 3。"
    exit 1
  fi
fi

echo "[2/6] 检查并配置 1GB Swap..."
if swapon --noheadings --show=NAME 2>/dev/null | grep -q .; then
  echo "检测到系统已有启用的 Swap，保留现有配置，不重复创建。"
elif [[ -e "${SWAP_FILE}" ]]; then
  echo "警告：${SWAP_FILE} 已存在但当前没有活动 Swap。为避免覆盖文件，跳过自动创建，请手动检查。"
else
  AVAILABLE_KB="$(df -Pk / | awk 'NR==2 {print $4}')"
  REQUIRED_KB=$((SWAP_SIZE_MB * 1024 + 65536))
  if [[ "${AVAILABLE_KB}" -lt "${REQUIRED_KB}" ]]; then
    echo "警告：根分区可用空间不足，无法创建 1GB Swap；继续安装面板。"
  else
    if command -v fallocate >/dev/null 2>&1 && fallocate -l "${SWAP_SIZE_MB}M" "${SWAP_FILE}"; then
      :
    elif dd if=/dev/zero of="${SWAP_FILE}" bs=1M count="${SWAP_SIZE_MB}" status=none; then
      :
    else
      rm -f "${SWAP_FILE}"
      echo "警告：Swap 文件创建失败；继续安装面板。"
    fi
    if [[ -f "${SWAP_FILE}" ]]; then
      chmod 600 "${SWAP_FILE}"
      if mkswap "${SWAP_FILE}" >/dev/null && swapon "${SWAP_FILE}"; then
        if ! grep -Fq "${SWAP_FILE} none swap sw 0 0" /etc/fstab; then
          echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
        fi
        echo "已创建并启用 1GB Swap，且已配置开机自动启用。"
      else
        echo "警告：Swap 初始化或启用失败；继续安装面板。"
      fi
    fi
  fi
fi

echo "[3/6] 配置每天凌晨 3:00 重启 SSR 服务..."
cat > /etc/systemd/system/ssr-daily-restart.service <<'UNIT'
[Unit]
Description=Daily restart of ShadowsocksR service

[Service]
Type=oneshot
ExecStart=/etc/init.d/ssrmu restart
UNIT

cat > /etc/systemd/system/ssr-daily-restart.timer <<'UNIT'
[Unit]
Description=Restart ShadowsocksR daily at 03:00

[Timer]
OnCalendar=*-*-* 03:00:00
Persistent=true
Unit=ssr-daily-restart.service

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now ssr-daily-restart.timer
echo "已设置每天服务器本地时间 03:00 自动重启 SSR（不重启整台服务器或 Web Panel）。"

echo "[3/5] 下载/更新 SSR Web Panel..."
if [[ -e "${INSTALL_DIR}" ]]; then
  if [[ ! -d "${INSTALL_DIR}/.git" ]]; then
    echo "错误：${INSTALL_DIR} 已存在但不是 Git 仓库。为避免覆盖文件，已停止。"
    exit 1
  fi
  origin="$(git -C "${INSTALL_DIR}" remote get-url origin 2>/dev/null || true)"
  if [[ "${origin}" != "${REPO_URL}" ]]; then
    echo "错误：${INSTALL_DIR} 的 Git 远程地址不是预期仓库，已停止。"
    exit 1
  fi
  git -C "${INSTALL_DIR}" fetch origin "${BRANCH}"
  git -C "${INSTALL_DIR}" checkout "${BRANCH}"
  git -C "${INSTALL_DIR}" pull --ff-only origin "${BRANCH}"
else
  git clone --depth 1 --branch "${BRANCH}" "${REPO_URL}" "${INSTALL_DIR}"
fi

if [[ ! -f "${INSTALL_DIR}/webpanel/install.sh" ]]; then
  echo "错误：下载完成，但没有找到 webpanel/install.sh。"
  exit 1
fi

echo "[5/6] 启动面板安装程序..."
bash "${INSTALL_DIR}/webpanel/install.sh"

echo
echo "[6/6] 检查服务状态..."
systemctl --no-pager --full status ssr-web-panel || true
echo
free -h
echo
echo "安装目录：${INSTALL_DIR}（请勿删除）"
echo "面板访问地址：http://服务器公网IP:65432"
echo "重要：在云服务器安全组/防火墙中，仅允许你自己的公网 IP 访问 TCP 65432。HTTP 不加密，请勿在公共 Wi-Fi 下登录。"
