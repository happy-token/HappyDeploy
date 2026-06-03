# HappyDeploy 服务器配置

## 服务器

| 服务器 | SSH 别名 | IP | 云厂商 | 用途 |
|--------|----------|-----|--------|------|
| **hk** | `ssh hk` | 64.90.6.33 | 海外 | 全部服务（HappyConsole + HappyAPIWeb + HappyCodeWeb + Caddy + 代理） |

Ubuntu 24.04 x86_64，root 用户。SSH 别名定义在 `~/.ssh/config`。端口 37264。

**凭证文件**：`HappyDeploy/.env`（本地，不入 git）

---

## 服务架构

```
Internet
  └── 64.90.6.33 (hk)
        ├── :80/443               → Caddy（自动 TLS，caddy-docker-proxy）
        │     ├── happy-token.cn  → happy-api (HappyAPIWeb)
        │     ├── api.happy-token.cn → happy-api (HappyAPIWeb)
        │     └── happy-code.cn   → happy-code (HappyCodeWeb)
        ├── :8000                 → Caddy Admin API
        └── mihomo                → 代理（Clash Meta）
```

所有服务通过 `/data/HappyServices/docker-compose.yml` 编排，`include` 子服务配置。

Caddy 使用 **caddy-docker-proxy** 插件，通过 Docker 容器 label 自动配置路由和 TLS。  
TLS 证书通过 **GoDaddy DNS-01 验证**自动获取，无需 ICP 备案。

---

## 部署

部署脚本负责**本地构建 + 上传源码**到 hk 服务器，服务重启由 hk 上的 docker compose 管理。

```bash
cd /Users/forever/workspace/config/HappyDeploy

# 部署 HappyConsole + HappyAPIWeb
bash deploy-token.sh            # 全量
bash deploy-token.sh console      # 仅后端
bash deploy-token.sh web          # 仅前端

# 部署 HappyCodeWeb
bash deploy-code.sh
```

**构建流程**：
1. 从 GitHub 拉取最新代码到本地 `/tmp/`
2. 本地构建（Go 交叉编译 / Next.js 静态导出）
3. rsync 上传到 `hk:/data/source/<项目名>/`
4. hk 服务器上的 docker compose 负责构建镜像和重启

---

## DNS 管理

域名注册在 **GoDaddy**，通过 `dns.sh` 管理。

```bash
# 查看 DNS 记录
bash dns.sh list happy-token.cn
bash dns.sh list happy-code.cn

# 同步域名到 hk
bash dns.sh sync-hk happy-token.cn
bash dns.sh sync-hk happy-code.cn

# 验证解析
bash dns.sh verify happy-token.cn
bash dns.sh verify happy-code.cn

# 手动设置记录
bash dns.sh set happy-code.cn A @ 64.90.6.33 600
```

> GoDaddy API 凭证在 `.env` 中：`GODADDY_API_KEY` / `GODADDY_API_SECRET`。  
> 如果直连不通，需要通过代理访问（`export https_proxy=http://127.0.0.1:7897`）。

---

## 服务说明

### HappyConsole（后端 API）

**源码**：`/Users/forever/workspace/HappyConsole`  
**部署**：Go 交叉编译 → rsync 到 hk，docker compose 构建镜像  
**端口**：容器内 8080

### HappyAPIWeb（营销站）

**源码**：`/Users/forever/workspace/HappyAPIWeb`  
**部署**：本地 `pnpm build` → rsync 到 hk，Dockerfile 打包 nginx  
**域名**：`happy-token.cn`、`api.happy-token.cn`

### HappyCodeWeb（产品站）

**源码**：`/Users/forever/workspace/HappyCodeWeb`  
**部署**：本地 `pnpm build` → rsync 到 hk，Dockerfile 打包 nginx  
**域名**：`happy-code.cn`

---

## 常用命令

```bash
# 服务状态（hk 服务器上）
ssh hk "docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"

# 查看日志
ssh hk "docker logs -f caddy"
ssh hk "docker logs -f happy-code"
ssh hk "docker logs -f happy-api"

# 重启服务
ssh hk "cd /data/HappyServices && docker compose restart"
ssh hk "cd /data/HappyServices && docker compose up -d --build"
```

---

## GitHub

| 仓库 | 说明 |
|------|------|
| [HappyDeploy](https://github.com/happy-token/HappyDeploy) | 部署脚本和配置（本项目） |
| [HappyConsole](https://github.com/happy-token/HappyConsole) | HappyToken 后端 |
| [HappyAPIWeb](https://github.com/happy-token/HappyAPIWeb) | HappyToken 营销站 |
| [HappyCodeWeb](https://github.com/happy-token/HappyCodeWeb) | HappyCode 产品站 |
