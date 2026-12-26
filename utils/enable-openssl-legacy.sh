#!/usr/bin/env bash
set -euo pipefail

SSR_DIR="${SSR_DIR:-/usr/local/shadowsocksr}"
SERVICE_SCRIPT="${SERVICE_SCRIPT:-/etc/init.d/ssrmu}"
OPENSSL_CONF_FILE="${SSR_DIR}/openssl-legacy.cnf"

if [[ "${EUID}" -ne 0 ]]; then
  echo "请使用 root 运行：sudo bash utils/enable-openssl-legacy.sh" >&2
  exit 1
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "未找到 openssl，停止操作。" >&2
  exit 1
fi

OPENSSL_VERSION="$(openssl version)"
if [[ ! "${OPENSSL_VERSION}" =~ OpenSSL\ 3\. ]]; then
  echo "当前版本不是 OpenSSL 3：${OPENSSL_VERSION}"
  echo "此脚本针对 OpenSSL 3 的 RC4 Legacy Provider，不自动修改其他版本。"
  exit 1
fi

MODULES_DIR="$(openssl version -m | sed -n 's/^MODULESDIR: "\(.*\)"$/\1/p')"
if [[ -z "${MODULES_DIR}" || ! -f "${MODULES_DIR}/legacy.so" ]]; then
  echo "未找到 OpenSSL Legacy Provider：${MODULES_DIR}/legacy.so" >&2
  exit 1
fi

if [[ ! -d "${SSR_DIR}" || ! -f "${SSR_DIR}/server.py" ]]; then
  echo "找不到 SSR 程序目录或 server.py：${SSR_DIR}" >&2
  exit 1
fi

if [[ ! -f "${SERVICE_SCRIPT}" ]]; then
  echo "找不到 SSR 启动脚本：${SERVICE_SCRIPT}" >&2
  exit 1
fi

cat > "${OPENSSL_CONF_FILE}" <<'EOF'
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
chmod 0644 "${OPENSSL_CONF_FILE}"

echo "验证 RC4..."
(
  cd "${SSR_DIR}"
  OPENSSL_CONF="${OPENSSL_CONF_FILE}" python - <<'PY'
from shadowsocks import encrypt
encrypt.try_cipher(b'openssl-legacy-provider-check', 'rc4')
print('RC4_TEST_OK')
PY
)

if ! grep -Fq 'OPENSSL_CONF=' "${SERVICE_SCRIPT}"; then
  NEEDLE='nohup "${python_ver}" "$BIN" a >> ssserver.log 2>&1 &'
  if ! grep -Fq "${NEEDLE}" "${SERVICE_SCRIPT}"; then
    echo "未找到预期的 SSR 启动命令，未修改启动脚本。" >&2
    exit 1
  fi

  BACKUP="${SERVICE_SCRIPT}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "${SERVICE_SCRIPT}" "${BACKUP}"
  python3 - "${SERVICE_SCRIPT}" "${OPENSSL_CONF_FILE}" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
conf = sys.argv[2]
text = path.read_text()
needle = 'nohup "${python_ver}" "$BIN" a >> ssserver.log 2>&1 &'
replacement = f'export OPENSSL_CONF="{conf}"\\n' + needle
if needle not in text:
    raise SystemExit("未找到预期启动命令，文件未修改")
path.write_text(text.replace(needle, replacement, 1))
PY
  echo "启动脚本已更新，备份：${BACKUP}"
else
  echo "启动脚本已有 OPENSSL_CONF 设置，未重复修改。"
fi

echo
echo "OpenSSL Legacy Provider 配置已就绪：${OPENSSL_CONF_FILE}"
echo "现在请手动执行：${SERVICE_SCRIPT} restart"
echo "脚本不会自动重启 SSR，也不会修改 mudb.json。"
