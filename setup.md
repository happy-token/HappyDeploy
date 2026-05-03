# Ali 服务器配置

**服务器**：阿里云 ECS，Ubuntu 24.04，x86_64，2GB 内存  
**IP**：47.252.72.77  
**SSH 别名**：`ssh ali`  
**凭证文件**：`HappyDeploy/.env`（本地，不入 git）

---

## 服务架构

```
Internet
  ├── :8443                  → Xray (VLESS+Reality)
  ├── happy-token.cn         → Caddy → /var/www/happy-token (营销站)
  ├── api.happy-token.cn     → Caddy → localhost:8081 (HappyToken)
  └── proxy.happy-token.cn   → Caddy → /var/www/proxy/sub (订阅文件)

localhost:8081  HappyToken 二进制（Go，systemd）
localhost:5432  PostgreSQL 16
localhost:6379  Redis
```

---

## 部署

所有部署操作通过 `HappyDeploy/deploy.sh` 完成，密钥读取自 `HappyDeploy/.env`。

```bash
cd /Users/forever/workspace/config/HappyDeploy

# 全量安装（重置后恢复，或首次部署）
bash deploy.sh

# 仅更新 HappyToken 二进制
bash deploy.sh update

# 仅更新营销站（本地 build 后 push 到 GitHub，再从服务器 pull）
cd /Users/forever/workspace/HappyAPIWeb
pnpm build && git add -A && git commit -m "build: 更新静态构建产物" && git push
cd /Users/forever/workspace/config/HappyDeploy
bash deploy.sh web
```

---

## HappyToken 服务

**源码仓库**：https://github.com/happy-token/HappyConsole（私有）  
**本地路径**：`/Users/forever/workspace/HappyConsole`  
**服务地址**：`https://api.happy-token.cn`  
**管理员邮箱**：见 `HappyDeploy/.env` → `HT_ADMIN_EMAIL`

**服务器文件**：
```
/root/workspace/happytoken/happytoken      # 二进制
/root/workspace/happytoken/data/           # 运行时数据
/root/workspace/happytoken/logs/           # 应用日志
/etc/systemd/system/happytoken.service     # systemd 服务
```

---

## 数据库

**PostgreSQL 16**：用户/库均为 `happytoken`，连接 `127.0.0.1:5432`  
密码见 `HappyDeploy/.env` → `HT_DB_PASSWORD`

**Redis**：无密码，`127.0.0.1:6379`

---

## Xray 代理

**协议**：VLESS + XTLS-Vision + Reality，端口 `8443`  
所有密钥见 `HappyDeploy/.env`

**VLESS 链接**（从 .env 各字段拼接）：
```
vless://<UUID>@47.252.72.77:8443?encryption=none&flow=xtls-rprx-vision
  &security=reality&sni=www.microsoft.com&fp=chrome
  &pbk=<PUBLIC_KEY>&sid=<SHORT_ID>&type=tcp&headerType=none#Ali-VLESS-Reality
```

**FClash**：直接粘贴 VLESS 链接导入即可。

---

## 订阅服务

订阅文件由 `deploy.sh` 自动生成，托管在 `proxy.happy-token.cn`。

> **DNS 要求**：需在 DNS 面板添加 `proxy.happy-token.cn` → `47.252.72.77` 的 A 记录。

| 格式 | URL |
|------|-----|
| 原始 VLESS 链接 | `https://proxy.happy-token.cn/raw.txt` |
| Base64 订阅（通用） | `https://proxy.happy-token.cn/sub.txt` |
| Clash YAML | `https://proxy.happy-token.cn/clash.yaml` |

更新密钥后重新运行 `deploy.sh` 可自动刷新订阅文件。

---

## 数据库初始化 SQL

重置后首次启动 HappyToken 后执行：

```bash
ssh ali "sudo -u postgres psql -d happytoken"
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
ssh ali "sudo -u postgres psql -d happytoken -c \"INSERT INTO settings (key,value) VALUES ('site_logo','\$LOGO_DATA') ON CONFLICT (key) DO UPDATE SET value=EXCLUDED.value;\""
```

---

## 常用命令

```bash
# 服务状态
ssh ali "bash /root/HappyDeploy/scripts/status.sh"

# 重启服务
ssh ali "systemctl restart happytoken"
ssh ali "systemctl restart xray caddy"

# 查看日志
ssh ali "journalctl -u happytoken -f"
ssh ali "journalctl -u xray -f"

# 重新生成 Xray 密钥（密钥丢失时）
ssh ali "bash /root/HappyDeploy/scripts/gen-keys.sh"
# 将输出填入 HappyDeploy/.env，重新运行 deploy.sh
```

---

## GitHub

| 仓库 | 说明 |
|------|------|
| [HappyConsole](https://github.com/happy-token/HappyConsole) | HappyToken 后端（sub2api fork） |
| [HappyAPIWeb](https://github.com/happy-token/HappyAPIWeb) | 营销站（Next.js 静态导出，含 out/） |
| [xray-server](https://github.com/happy-token/xray-server) | 部署模板备份（HappyDeploy/ 镜像） |
