#!/usr/bin/env bash
set -Eeuo pipefail

REPO_URL="https://github.com/hz-zxwl/shadowsocksr.git"
BRANCH="codex/web-panel-mvp"
INSTALL_DIR="/opt/ssr-web-panel"
SSR_DIR="/usr/local/shadowsocksr"

if [[ "${EUID}" -ne 0 ]]; then
  echo "请使用 root 运行此脚本。"
  exit 1
fi

if [[ ! -f "${SSR_DIR}/mudb.json" ]]; then
  echo "错误：未找到 ${SSR_DIR}/mudb.json"
  echo "请先确认 SSR manyuser 已安装并正常运行。本脚本不会安装或修改 SSR 核心。"
  exit 1
fi
if [[ ! -x /etc/init.d/ssrmu ]]; then
  echo "错误：未找到可执行的 /etc/init.d/ssrmu"
  echo "请先确认现有 SSR 服务控制脚本正常。"
  exit 1
fi

if ! command -v apt-get >/dev/null 2>&1; then
  echo "当前一键安装脚本面向 Debian/Ubuntu（apt-get）。"
  exit 1
fi

echo "[1/4] 安装必要系统依赖..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl git python3 python3-venv python3-pip

echo "[2/4] 下载/更新 SSR Web Panel..."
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
  echo "错误：下载完成，但没有找到 webpanel/install.sh"
  exit 1
fi

echo "[3/4] 启动面板安装程序..."
bash "${INSTALL_DIR}/webpanel/install.sh"

echo
echo "[4/4] 安装流程已执行。检查服务状态..."
systemctl --no-pager --full status ssr-web-panel || true

echo
echo "安装目录：${INSTALL_DIR}"
echo "请保留该目录，不要删除（systemd 从这里运行面板）。"
echo "在 Windows PowerShell 新开一个窗口，执行："
echo "ssh -L 65432:127.0.0.1:65432 root@服务器公网IP"
echo "保持 SSH 窗口开启，然后浏览器打开：http://127.0.0.1:65432"
