# Debian 12：手动安装 SSR，自动配置 OpenSSL 兼容和 Web 管理面板

本方案将 SSR 核心安装与 Web 管理面板安装分开：

- **SSR 核心由管理员手动安装和维护**，本脚本不会克隆、覆盖、替换或迁移 SSR。
- 本脚本负责检查 Debian 12 / OpenSSL 3，配置 SSR 进程所需的 Legacy Provider 兼容环境，并安装 Web 管理面板。
- 现有 `mudb.json` 和 SSR 服务控制脚本会保留。

## 前置条件

在全新或已有 Debian 12 服务器上，先自行完成 SSR many-user 安装，并确认：

- SSR 目录为 `/usr/local/shadowsocksr`。
- `/usr/local/shadowsocksr/server.py` 存在。
- `/usr/local/shadowsocksr/mudb.json` 存在。
- `/etc/init.d/ssrmu` 存在且可执行。
- SSR 服务可以通过 `/etc/init.d/ssrmu start|stop|restart|status` 管理。

如果你的 SSR 安装路径不同，可在运行脚本前设置 `SSR_DIR`；但当前 Web 面板安装脚本默认读取 `/usr/local/shadowsocksr/mudb.json`，因此非默认路径还需要同步调整面板配置，建议先使用默认路径。

## 一键配置 OpenSSL 兼容并安装面板

先下载并检查脚本，再以 root 运行：

```bash
curl -fsSLO https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh
less install-debian12.sh
bash install-debian12.sh
```

脚本会：

1. 验证系统为 Debian 12，并检查现有 SSR 文件、数据库和服务控制脚本。
2. 安装 Web 面板所需的 Git、Python 3、venv 和编译依赖。
3. 检查 OpenSSL 3 和 `legacy.so`。
4. 在 SSR 目录创建独立的 `openssl-legacy.cnf`，并验证 RC4、AES 初始化。
5. 通过 systemd drop-in 为现有 `ssrmu.service` 设置 `OPENSSL_CONF`，不直接改写 `/etc/init.d/ssrmu`。
6. 重启现有 SSR 服务并确认服务处于 active 状态。
7. 将面板源码下载到 `/opt/ssr-web-panel-src`，不会写入或替换 SSR 目录中的核心文件。
8. 运行面板安装程序，交互设置面板用户名和密码，并启动 `ssr-web-panel`。

脚本发现现有面板环境文件或面板源码目录时会停止，不会覆盖已有配置。

## 安装后检查

```bash
/etc/init.d/ssrmu status
systemctl status ssrmu.service --no-pager
systemctl status ssr-web-panel --no-pager
systemctl cat ssrmu.service
free -h
tail -n 50 /usr/local/shadowsocksr/ssserver.log
```

浏览器访问 `http://服务器公网IP:65432`。请在云安全组或防火墙中将 TCP 65432 的来源限制为自己的固定公网 IP，不要对全网开放。当前面板使用 HTTP，不加密登录信息；生产使用建议配置 HTTPS 反向代理。

## 服务管理

SSR 由你原有的服务脚本管理：

```bash
/etc/init.d/ssrmu start
/etc/init.d/ssrmu stop
/etc/init.d/ssrmu restart
/etc/init.d/ssrmu status
```

Web 面板由 systemd 管理：

```bash
systemctl restart ssr-web-panel
systemctl status ssr-web-panel --no-pager
journalctl -u ssr-web-panel -n 100 --no-pager
```

## 重要说明

- 脚本不创建新的 `mudb.json`，不清空用户，不迁移旧数据，也不修改 SSR 核心代码。
- Legacy Provider 会重新启用 RC4 等过时算法，仅为兼容旧版 SSR 所需；不要将其作为新项目的默认加密方案。
- OpenSSL 配置通过 systemd 环境覆盖应用于 `ssrmu.service`，不会修改系统全局 OpenSSL 配置。若你的 SSR 不是由 systemd 管理，需自行在启动脚本中设置 `OPENSSL_CONF`。
- Web 面板默认 HTTP 监听 TCP 65432，必须限制访问来源。
- 本脚本尚需在干净 Debian 12 测试机上完成端到端验证后，才建议用于生产环境。
