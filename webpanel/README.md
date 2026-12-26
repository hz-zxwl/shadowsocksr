# SSR Web Panel

这是一个为本仓库 `manyuser` 模式设计的轻量网页管理面板。它直接读写现有的 `mudb.json`，不迁移用户数据，也不修改 ShadowsocksR 的代理核心。

## 第一版功能

- 管理员登录与 CSRF 防护
- 查看系统负载、内存、硬盘和流量汇总
- 查看 SSR 服务运行状态
- 启动、停止、重启 SSR 服务
- 新增、编辑、删除和停用用户
- 查看与清零用户流量
- 查看 systemd 运行日志
- 移动端自适应后台界面

## 一键安装（Debian / Ubuntu / CentOS 7）

在服务器 SSH 终端以 root 身份执行下面这一条命令，脚本会自动识别系统类型，安装系统依赖、下载/更新面板代码并启动安装程序：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/codex/web-panel-mvp/webpanel/quick-install.sh)
```

支持 Debian 12、Ubuntu，以及 CentOS/RHEL 系列（CentOS 7 使用 EPEL 的 Python 3.6）。安装时会先检查 Swap：如果系统没有启用任何 Swap，且磁盘空间足够，会创建并启用 1GB Swap 文件（`/swapfile-ssr-web-panel`），并写入 `/etc/fstab` 以便重启后自动启用；如果已有 Swap，则保留现有配置不重复创建。随后设置每天凌晨 3:00（服务器本地时间）自动重启 SSR 服务，并提示设置面板用户名、管理员密码及 SSR 服务名（默认 `ssrmu`）。自动重启通过 systemd timer 执行，只重启 `/etc/init.d/ssrmu`，不会重启整台服务器或 Web Panel。CentOS 7 已停止维护，旧软件源或 EPEL 不可用时可能需要先修复 yum 软件源；建议新服务器优先使用 Debian 12。安装器要求现有 SSR 已安装在 `/usr/local/shadowsocksr`，且 `mudb.json` 与 `/etc/init.d/ssrmu` 存在；它不会安装、覆盖或修改 SSR 核心和现有用户数据。

面板代码固定放在 `/opt/ssr-web-panel`，因为 systemd 服务会从该目录运行，请勿删除该目录。安装完成后面板监听 `0.0.0.0:65432`，可通过 `http://服务器公网IP:65432` 直接访问，不再需要 SSH 隧道。

**重要安全提醒：** 这是纯 HTTP，不会加密登录密码、会话 Cookie 或管理操作。即使你只打算自己使用，公网监听也意味着端口对互联网可达。请务必在 AWS 安全组（或服务器防火墙）中，将 TCP 65432 的来源限制为你自己的固定公网 IP（`你的公网IP/32`），不要设置为 `0.0.0.0/0`；不要在公共 Wi-Fi 或不可信网络中登录。若你的公网 IP 经常变化，需要同步更新安全组来源规则。仅设置面板强密码不能替代来源 IP 限制。

## 手动测试运行

```bash
cd webpanel
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
export SSR_PANEL_SECRET="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
export SSR_PANEL_USERNAME=admin
export SSR_PANEL_PASSWORD='change-this-password'
export SSR_MUDB_PATH="$(cd .. && pwd)/mudb.json"
export SSR_PANEL_DRY_RUN=1
.venv/bin/python app.py
```

浏览器打开 `http://127.0.0.1:6677`。`SSR_PANEL_DRY_RUN=1` 时不会真正调用 systemctl。

## 配置

| 环境变量 | 说明 | 默认值 |
|---|---|---|
| `SSR_PANEL_SECRET` | Flask 会话密钥，生产环境必须固定设置 | 每次启动随机生成 |
| `SSR_PANEL_USERNAME` | 管理员用户名 | `admin` |
| `SSR_PANEL_PASSWORD` | 管理员密码 | 无，未配置时禁止登录 |
| `SSR_PANEL_PASSWORD_HASH` | Werkzeug 密码哈希，可替代明文密码 | 无 |
| `SSR_MUDB_PATH` | SSR 用户数据库路径 | 仓库根目录的 `mudb.json` |
| `SSR_SERVICE_NAME` | SSR 服务名 | `shadowsocksr` |
| `SSR_CONTROL_SCRIPT` | SysV 服务控制脚本；设置后优先于 systemd | 无 |
| `SSR_LOG_PATH` | SSR 文本日志路径；设置后优先于 journalctl | 无 |
| `SSR_PANEL_BIND` | 面板监听地址 | `127.0.0.1` |
| `SSR_PANEL_PORT` | 面板监听端口 | `6677` |
| `SSR_PUBLIC_HOST` | SSR 链接使用的服务器 IP 或域名；留空时使用面板访问地址 | 留空 |
| `SSR_PANEL_HTTPS` | HTTPS 反代时设为 `1`，启用 Secure Cookie | `0` |
| `SSR_PANEL_DRY_RUN` | 设为 `1` 时不执行服务控制命令 | `0` |

## 安全说明

- 面板只允许预定义的 `systemctl start/stop/restart`，不接受任意 Shell 命令。
- `mudb.json` 使用同目录临时文件原子替换，避免写入中断造成数据损坏。
- 公网 HTTP 模式必须通过云安全组/防火墙限制来源 IP；HTTP 本身不提供传输加密。
- `/etc/ssr-panel.env` 权限由安装脚本设为仅 root 可读，密码只保存单向哈希。

## 测试

```bash
cd webpanel
PYTHONPATH=. .venv/bin/python -m unittest discover -s tests -v
```
