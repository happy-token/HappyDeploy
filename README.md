# HappyDeploy

HappyToken 系列服务的一键部署脚本。本地构建源码 → rsync 上传 → hk 服务器 docker compose 编排运行。

## 服务器

| 服务器 | SSH | IP | 系统 | 用途 |
|--------|-----|-----|------|------|
| **hk** | `ssh hk` | 64.90.6.33:37264 | Debian 12 | 全部服务 |

SSH 别名定义在 `~/.ssh/config`，root 用户。

## 服务架构

```
Internet
  └── 64.90.6.33 (hk)
        ├── :80/443               → Caddy（caddy-docker-proxy + GoDaddy DNS-01 自动 TLS）
        │     ├── happy-token.cn        → happy-api (HappyAPIWeb)
        │     ├── api.happy-token.cn    → happy-api
        │     └── happy-code.cn        → happy-code (HappyCodeWeb)
        └── mihomo                → 代理（Clash Meta, 按需启动）
```

所有服务在 `/data/HappyServices/docker-compose.yml` 编排，Caddy 通过容器 label 自动发现路由和 TLS，无需手动配置。

## 快速开始

```bash
cd /Users/forever/workspace/config/HappyDeploy
cp .env.example .env   # 编辑填入 GITHUB_TOKEN、GODADDY_API_KEY 等

# 部署
bash deploy-token.sh            # HappyConsole + HappyAPIWeb
bash deploy-token.sh console    # 仅 HappyConsole
bash deploy-token.sh web        # 仅 HappyAPIWeb
bash deploy-code.sh             # HappyCodeWeb
```

## 服务

| 服务 | 脚本 | 源码路径 | 域名 |
|------|------|----------|------|
| HappyConsole | `deploy-token.sh console` | `~/workspace/HappyConsole` | api.happy-token.cn |
| HappyAPIWeb | `deploy-token.sh web` | `~/workspace/HappyAPIWeb` | happy-token.cn |
| HappyCodeWeb | `deploy-code.sh` | `~/workspace/HappyCodeWeb` | happy-code.cn |

**构建流程**：GitHub 拉取到本地 `/tmp/` → Go 交叉编译 / Next.js 静态导出 → rsync 到 `hk:/data/source/<项目名>/` → hk 上 docker compose 构建镜像并重启。

## DNS 管理

域名在 **GoDaddy**，通过 `dns.sh` 操作。

```bash
bash dns.sh list happy-token.cn          # 列出所有记录
bash dns.sh set happy-code.cn A @ <IP>   # 设置单条记录
bash dns.sh sync-hk happy-token.cn       # 一键同步到 hk
bash dns.sh verify happy-code.cn         # 验证解析
```

GoDaddy API 凭证在 `.env` 中。如果直连不通，先 `export https_proxy=http://127.0.0.1:7897`。

## 常用命令

```bash
# 服务状态
ssh hk "docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'"

# 日志
ssh hk "docker logs -f caddy"
ssh hk "docker logs -f happy-api"

# 重启
ssh hk "cd /data/HappyServices && docker compose up -d --build"
```

## 仓库

| 仓库 | 说明 |
|------|------|
| [HappyDeploy](https://github.com/happy-token/HappyDeploy) | 本项目 |
| [HappyConsole](https://github.com/happy-token/HappyConsole) | 后端 API |
| [HappyAPIWeb](https://github.com/happy-token/HappyAPIWeb) | 营销站 |
| [HappyCodeWeb](https://github.com/happy-token/HappyCodeWeb) | 产品站 |

## 许可证

MIT
