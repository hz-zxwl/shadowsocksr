# Debian 12 一键部署 SSR 多用户服务

本分支把 Debian 12 / Python 3.11 兼容部署与 OpenSSL 3 Legacy Provider 修复集中记录，供全新服务器使用。

## 适用范围

- 全新 Debian 12 服务器。
- 本仓库的 SSR many-user 代码，启动命令为 `server.py a`。
- 需要 `auth_chain_a` 等依赖 RC4 的旧版 SSR 配置时，使用专用 OpenSSL 3 Legacy Provider 配置。

**不要在已经运行的生产服务器上直接执行一键安装脚本。** 安装脚本发现 `/usr/local/shadowsocksr` 已存在会停止，不会覆盖现有目录或用户数据库。

## 一键安装

先审阅脚本内容，再以 root 运行：

```bash
curl -fsSLO https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh
less install-debian12.sh
bash install-debian12.sh
```

也可以在 shell 中使用远程执行形式，但建议先下载审阅：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/hz-zxwl/shadowsocksr/debian12-oneclick-installer/install-debian12.sh)
```

## 安装后

脚本会安装系统依赖、克隆本分支、创建 Python 虚拟环境、安装仓库根目录的 `requirements.txt`（若存在）、验证 RC4/AES，并写入 SSR 专用 OpenSSL 配置和 SysV 启动脚本。

脚本**不会自动启动 SSR**。检查 `mudb.json` 后手动启动：

```bash
python3 -m json.tool /usr/local/shadowsocksr/mudb.json >/dev/null
/etc/init.d/ssrmu start
ps aux | grep '[s]erver.py'
tail -n 30 /usr/local/shadowsocksr/ssserver.log
```

## 迁移既有用户数据

如需迁移原服务器用户，请先单独备份并安全复制 `mudb.json`，不要将真实用户数据库提交到 GitHub。新部署默认数据不会自动包含旧用户、端口、密码和流量记录。

## 重要说明

- Legacy Provider 会启用 RC4 等过时算法，仅为旧版 SSR 兼容性所需，不建议新系统或新协议使用弱算法。
- `OPENSSL_CONF` 仅在 SSR 启动进程环境内设置，不修改系统全局 OpenSSL 配置。
- 一键脚本适用于仓库当前代码结构；如上游依赖或 SSR 启动方式变化，应先在测试机验证。
- 安装成功不代表网络线路质量、端口可达性或客户端配置已经验证。
