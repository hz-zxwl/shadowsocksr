# Debian 12 一键部署：SSR 多用户服务 + OpenSSL 3 兼容 + Web 管理面板

本分支用于在**全新 Debian 12 服务器**上部署本仓库的 SSR many-user 服务和 Web 管理面板，并预先处理 Debian 12 / OpenSSL 3 的 RC4 Legacy Provider 兼容问题。

## 适用范围与重要限制

- 仅支持 Debian 12。
- 仅用于全新服务器。脚本发现 `/usr/local/shadowsocksr` 或 `/etc/ssr-panel.env` 已存在时会停止，避免覆盖已有用户数据或面板配置。
- 使用仓库内的 `server.py a` many-user 服务和 `mudb.json`。
- 需要 `auth_chain_a` 等旧协议时，SSR 进程通过独立的 `openssl-legacy.cnf` 加载 OpenSSL Legacy Provider。
- 一键安装会交互询问 Web 面板用户名和密码。面板密码至少 10 位。
- 脚本会启动 SSR 和 Web 面板。首次安装仓库自带的 `mudb.json` 是空数组，不会凭空带入旧服务器用户。

## 一键安装

建议先下载并检查脚本，再以 root 执行：

```bash
curl -fsSLO https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh
less install-debian12.sh
bash install-debian12.sh
```

也可以直接执行：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh)
```

## 安装过程

脚本依次执行：

1. 验证系统为 Debian 12，拒绝覆盖已有 SSR 或面板配置。
2. 安装 Git、Python 3、venv、OpenSSL 和编译依赖。
3. 克隆当前安装分支到 `/usr/local/shadowsocksr`。
4. 检查 OpenSSL 3 和 `legacy.so`，写入 SSR 专用 OpenSSL 配置。
5. 使用 SSR 自带的加密模块验证 RC4 与 AES 初始化。
6. 创建 `/etc/init.d/ssrmu` 服务脚本并配置开机启动。
7. 启动 SSR 服务。
8. 执行 `webpanel/install.sh`，创建面板虚拟环境、生成随机 Flask Secret 和密码哈希、安装 systemd 服务。
9. 面板默认监听 TCP 65432。

## 安装后检查

```bash
/etc/init.d/ssrmu status
systemctl status ssr-web-panel --no-pager
free -h
tail -n 50 /usr/local/shadowsocksr/ssserver.log
```

浏览器访问 `http://服务器公网IP:65432`。请在云服务商安全组或防火墙中将 TCP 65432 的来源限制为你自己的固定公网 IP（例如 `x.x.x.x/32`），不要对全网开放。当前面板使用 HTTP，不加密登录信息；生产使用建议配置 HTTPS 反向代理。

## 迁移旧服务器用户

新安装的 `/usr/local/shadowsocksr/mudb.json` 是空数组。需要迁移旧用户时：

1. 在旧服务器先备份 `mudb.json`，并确保文件传输通道安全。
2. 停止旧服务或在维护窗口复制一致的数据快照。
3. 将文件安全传输到新服务器的 `/usr/local/shadowsocksr/mudb.json`。
4. 设置合适的 root 权限后重启 SSR：`/etc/init.d/ssrmu restart`。
5. 检查面板用户数量、端口监听和客户端实际连接。

**不要把真实的 `mudb.json`、用户密码、端口映射或日志提交到 GitHub。** 迁移前后都保留独立备份。

## 服务管理

```bash
/etc/init.d/ssrmu start
/etc/init.d/ssrmu stop
/etc/init.d/ssrmu restart
/etc/init.d/ssrmu status

systemctl restart ssr-web-panel
systemctl status ssr-web-panel --no-pager
journalctl -u ssr-web-panel -n 100 --no-pager
```

## 安全说明

- Legacy Provider 会重新启用 RC4 等过时算法，仅为兼容旧版 SSR 所需；不要将其作为新项目的默认加密方案。
- `OPENSSL_CONF` 只由 SSR 服务启动脚本设置，不修改系统全局 OpenSSL 配置。
- Web 面板可管理用户密码、端口和流量数据，必须限制管理端口来源；不要把 HTTP 面板直接暴露给整个互联网。
- 一键安装不包含云安全组配置、域名、TLS 证书、线路质量优化或用户数据迁移。
- 安装脚本和面板代码在全新 Debian 12 测试机完成端到端验证后，才建议用于生产环境。
