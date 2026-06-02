# HappyDeploy 服务器配置

## 服务器概览

| 服务器 | SSH 别名 | IP | 云厂商 | 用途 | ICP 备案拦截 |
|--------|----------|-----|--------|------|-------------|
| **tx** | `ssh tx` | 101.42.109.163 | 腾讯云 | HappyToken API + HappyAPIWeb + Xray 代理 + DB | **拦截！** 未备案域名 HTTP/HTTPS 被 DNSPod 阻断 |
| **hs** | `ssh hs` | 101.96.195.224 | 火山引擎 | HappyCodeWeb 产品站 | 不拦截 |
| **ali**（旧） | `ssh ali` | 47.252.72.77 | 阿里云（美国） | 回退/备份 | 不拦截（海外节点） |

所有服务器均为 Ubuntu 24.04 x86_64，root 用户。SSH 别名定义在 `~/.ssh/config`。

**凭证文件**：`HappyDeploy/.env`（本地，不入 git）

### ⚠️ ICP 备案与云厂商拦截

**腾讯云会通过 DNSPod 拦截未备案域名的 HTTP 请求**。这会导致：

1. **Let's Encrypt HTTP-01 / TLS-ALPN-01 验证失败** — 验证请求被 `dnspod.qcloud.com` 的域名封禁页面拦截
2. **Caddy 无法自动获取 TLS 证书** — 即便是最新版也不行

**解决方案**：使用 DNS-01 验证（`acme.sh` + GoDaddy API）签发通配符证书，绕过 HTTP 验证。证书配置为静态文件加载到 Caddy。

```
# tx 的 Caddy 使用静态通配符证书（acme.sh 签发，DNS-01 验证）
tls /etc/ssl/happy-token/fullchain.pem /etc/ssl/happy-token/privkey.pem
```

证书续期通过本地 crontab 自动执行 `acme.sh --cron`。

> **注意**：备案完成后，可以换回 Caddy 自动 TLS 管理，删掉 `tls` 指令即可。

---

## 服务架构

```
Internet
  ├── 101.42.109.163 (tx)
  │     ├── :80/443               → Caddy（自动 TLS）
  │     │     ├── happy-token.cn  → localhost:8082 (HappyAPIWeb Docker/nginx)
  │     │     ├── api.happy-token.cn → localhost:8081 (HappyToken Go)
  │     │     └── proxy.happy-token.cn → /var/www/proxy/sub (订阅文件)
  │     ├── :8443                 → Xray (VLESS+Reality)
  │     ├── :8388                 → SOCKS5
  │     ├── :5432                 → PostgreSQL 16
  │     └── :6379                 → Redis

  └── 101.96.195.224 (hs)
        ├── :80/443               → Caddy（自动 TLS）
        │     └── happy-code.cn   → localhost:8083 (HappyCodeWeb Docker/nginx)
        └── HappyCodeWeb Docker container (nginx, port 8083)
```

---

## 部署

所有部署操作通过 `HappyDeploy/` 目录下的脚本完成，密钥读取自 `HappyDeploy/.env`。

### 部署 Tx 服务器（HappyToken + HappyAPIWeb）

```bash
cd /Users/forever/workspace/config/HappyDeploy

# 全量安装（首次部署或重置）
bash deploy.sh

# 仅更新 HappyToken 二进制
bash deploy.sh update

# 仅更新 HappyAPIWeb（Docker 重建）
bash deploy.sh web
```

### 部署 Hs 服务器（HappyCodeWeb）

```bash
cd /Users/forever/workspace/config/HappyDeploy
bash deploy-happycode.sh
```

---

## HappyToken 服务

**源码仓库**：https://github.com/happy-token/HappyConsole（私有）  
**本地路径**：`/Users/forever/workspace/HappyConsole`  
**服务地址**：`https://api.happy-token.cn`  
**管理员邮箱**：见 `HappyDeploy/.env` → `HT_ADMIN_EMAIL`  
**部署目标**：tx 服务器

**服务器文件**：
```
/root/workspace/happytoken/happytoken      # Go 二进制
/root/workspace/happytoken/data/           # 运行时数据
/etc/systemd/system/happytoken.service     # systemd 服务
```

---

## 数据库

**部署目标**：tx 服务器  
**PostgreSQL 16**：用户/库均为 `happytoken`，连接 `127.0.0.1:5432`  
密码见 `HappyDeploy/.env` → `HT_DB_PASSWORD`

**Redis**：无密码，`127.0.0.1:6379`（tx 服务器）

---

## Xray 代理

**部署目标**：tx 服务器  
**协议**：VLESS + XTLS-Vision + Reality，端口 `8443`  
所有密钥见 `HappyDeploy/.env`

**VLESS 链接**（由 deploy.sh 自动生成）：
```
vless://<UUID>@101.42.109.163:8443?encryption=none&flow=xtls-rprx-vision
  &security=reality&sni=www.microsoft.com&fp=chrome
  &pbk=<PUBLIC_KEY>&sid=<SHORT_ID>&type=tcp&headerType=none#Ali-VLESS-Reality
```

---

## 订阅服务

订阅文件由 `deploy.sh` 自动生成，托管在 `proxy.happy-token.cn`。

| 格式 | URL |
|------|-----|
| 原始 VLESS 链接 | `https://proxy.happy-token.cn/raw.txt` |
| Base64 订阅（通用） | `https://proxy.happy-token.cn/sub.txt` |
| Clash YAML | `https://proxy.happy-token.cn/clash.yaml` |

---

## DNS 管理

域名注册在 **GoDaddy**，通过 `dns.sh` 脚本管理 DNS 记录。

GoDaddy API 凭证见 `HappyDeploy/.env` → `GODADDY_API_KEY` / `GODADDY_API_SECRET`。

```bash
cd /Users/forever/workspace/config/HappyDeploy

# 查看当前 DNS 记录
bash dns.sh list happy-token.cn
bash dns.sh list happy-code.cn

# 同步域名到指定服务器
bash dns.sh sync-tx happy-token.cn    # → tx IP
bash dns.sh sync-hs happy-code.cn     # → hs IP
bash dns.sh sync-ali happy-token.cn   # → ali IP（回退）

# 验证 DNS 解析
bash dns.sh verify happy-token.cn
bash dns.sh verify happy-code.cn

# 手动设置单条记录
bash dns.sh set happy-code.cn A @ 101.96.195.224 600
bash dns.sh set happy-code.cn CNAME www @ 3600
```

---

## HappyAPIWeb 营销站

**源码仓库**：https://github.com/happy-token/HappyAPIWeb（私有）  
**本地路径**：`/Users/forever/workspace/HappyAPIWeb`  
**站点地址**：`https://happy-token.cn`  
**部署目标**：tx 服务器  
**部署方式**：Docker（多阶段构建：Node.js 构建 + nginx 服务）

**服务器文件**：
```
/root/happyapiweb/                     # 项目源码
/root/happyapiweb/Dockerfile           # 构建定义
/root/happyapiweb/docker-compose.yml   # 部署配置
```

---

## HappyCodeWeb 产品站

**源码仓库**：https://github.com/happy-token/HappyCodeWeb  
**本地路径**：`/Users/forever/workspace/HappyCodeWeb`  
**站点地址**：`https://happy-code.cn`  
**部署目标**：hs 服务器  
**部署方式**：Docker（多阶段构建：Node.js 构建 + nginx 服务）

**服务器文件**：
```
/root/happycodeweb/                    # 项目源码
/root/happycodeweb/Dockerfile          # 构建定义
/root/happycodeweb/docker-compose.yml  # 部署配置
```

---

## 数据库初始化 SQL

重置后首次启动 HappyToken 后执行（目标：tx 服务器）：

```bash
ssh tx "sudo -u postgres psql -d happytoken"
```

```sql
INSERT INTO settings (key, value) VALUES
  ('registration_enabled', 'true'),
  ('site_name', 'HappyToken'),
  ('site_subtitle', '为国内开发者的大模型 API 中转服务'),
  ('api_base_url', 'https://api.happy-token.cn/v1'),
  ('frontend_url', 'https://api.happy-token.cn'),
  ('doc_url', 'https://happy-token.cn/docs/quickstart'),
  ('contact_info', '邮件：hi@happy-token.cn')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
```

Logo 写入：

```bash
LOGO_DATA="data:image/svg+xml;base64,$(base64 -i /Users/forever/workspace/TokenUsage/resources/icon.svg | tr -d '\n')"
ssh tx "sudo -u postgres psql -d happytoken -c \"INSERT INTO settings (key,value) VALUES ('site_logo','\$LOGO_DATA') ON CONFLICT (key) DO UPDATE SET value=EXCLUDED.value;\""
```

---

## 常用命令

```bash
# ── tx 服务器 ────────────────────────────
# 服务状态
ssh tx "docker ps && systemctl status happytoken caddy --no-pager"

# 重启服务
ssh tx "systemctl restart happytoken xray caddy"
ssh tx "cd /root/happyapiweb && docker compose up -d"

# 查看日志
ssh tx "journalctl -u happytoken -f"
ssh tx "docker logs -f happyapiweb"

# ── hs 服务器 ────────────────────────────
# 服务状态
ssh hs "docker ps && systemctl status caddy --no-pager"

# 重启服务
ssh hs "cd /root/happycodeweb && docker compose up -d"
ssh hs "systemctl restart caddy"

# 查看日志
ssh hs "docker logs -f happycodeweb"

# ── ali 服务器（旧，回退用） ──────────────
ssh ali "bash /root/HappyDeploy/scripts/status.sh"
ssh ali "systemctl restart happytoken xray caddy"
```

---

## 回退方案

如需紧急回退到 ali 服务器：

```bash
# 1. DNS 切回 ali
bash dns.sh sync-ali happy-token.cn
bash dns.sh sync-ali happy-code.cn

# 2. 在 ali 上重启服务
ssh ali "systemctl restart happytoken caddy"

# 3. 验证
bash dns.sh verify happy-token.cn
bash dns.sh verify happy-code.cn
```

---

## GitHub

| 仓库 | 说明 |
|------|------|
| [HappyConsole](https://github.com/happy-token/HappyConsole) | HappyToken 后端 |
| [HappyAPIWeb](https://github.com/happy-token/HappyAPIWeb) | HappyToken 营销站（Next.js + Docker） |
| [HappyCodeWeb](https://github.com/happy-token/HappyCodeWeb) | HappyCode 产品站（Next.js + Docker） |
| [xray-server](https://github.com/happy-token/xray-server) | 部署模板备份 |
