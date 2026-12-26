# Debian 12 / OpenSSL 3：SSR RC4 兼容修复

旧版 SSR 的 `auth_chain_a` 协议会在协议握手过程中使用 RC4。Debian 12 的 OpenSSL 3 默认只启用 default provider，RC4 位于 legacy provider；在未启用 legacy provider 时，SSR 可能记录 `can not initialize cipher context`，并在旧版 ctypes/OpenSSL 调用路径中出现进程崩溃。

本仓库提供 `utils/enable-openssl-legacy.sh`，用于在 Debian 12 / OpenSSL 3 环境中为现有 SSR 服务单独启用 Legacy Provider。

## 使用方法

在 SSR 服务器上，从仓库目录以 root 身份运行：

```bash
bash utils/enable-openssl-legacy.sh
```

脚本会：

1. 检查 OpenSSL 主版本为 3，并确认 `legacy.so` 存在。
2. 在 `/usr/local/shadowsocksr/openssl-legacy.cnf` 写入 default + legacy provider 配置。
3. 使用该配置测试 SSR 的 RC4 初始化。
4. 在 `/etc/init.d/ssrmu` 启动命令前设置 `OPENSSL_CONF`，并在修改前备份启动脚本。
5. 提示管理员手动重启服务；脚本不会自动重启。

## 验证

脚本成功后，按提示重启 SSR，再检查服务进程和实际客户端连接：

```bash
/etc/init.d/ssrmu restart
ps aux | grep '[s]erver.py'
```

## 回滚

将脚本输出的备份文件恢复到 `/etc/init.d/ssrmu`，并移除 `/usr/local/shadowsocksr/openssl-legacy.cnf`。回滚前先停止 SSR。不要删除或覆盖 `mudb.json`。

## 安全与范围

- 仅对 SSR 启动进程设置 `OPENSSL_CONF`，不修改系统全局 OpenSSL 配置。
- 不修改 SSR 用户数据库、用户端口、密码或流量记录。
- Legacy Provider 会重新启用 RC4 等过时算法，仅用于需要兼容旧协议的 SSR 进程；不要把它作为新项目的默认加密方案。
- 此修复不等于修复所有 OpenSSL 3 / SSR 兼容问题；部署后仍需检查日志并进行真实客户端连接测试。
