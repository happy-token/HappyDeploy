# HappyDeploy

HappyToken 系列服务的一键部署脚本。本地构建，rsync 上传，服务器端 docker compose 编排运行。

## 架构

```
本地 macOS                           hk 服务器 (64.90.6.33)
─────────                           ─────────────────────
git pull → Go 交叉编译 / pnpm build → rsync 上传 → docker compose build & up
```

## 服务

| 服务 | 脚本 | 域名 |
|------|------|------|
| HappyConsole（后端 API） | `deploy-token.sh console` | api.happy-token.cn |
| HappyAPIWeb（营销站） | `deploy-token.sh web` | happy-token.cn |
| HappyCodeWeb（产品站） | `deploy-code.sh` | happy-code.cn |

## 快速开始

```bash
cd /Users/forever/workspace/config/HappyDeploy

# 1. 配置环境变量
cp .env.example .env
# 编辑 .env，填入 GITHUB_TOKEN、GODADDY_API_KEY 等

# 2. 部署
bash deploy-token.sh              # HappyConsole + HappyAPIWeb
bash deploy-code.sh               # HappyCodeWeb

# 3. DNS（如需要）
bash dns.sh sync-hk happy-token.cn
bash dns.sh sync-hk happy-code.cn
```

## 文件

```
.
├── deploy-token.sh    # 部署 HappyConsole + HappyAPIWeb
├── deploy-code.sh     # 部署 HappyCodeWeb
├── dns.sh             # GoDaddy DNS 管理
├── setup.md           # 详细架构文档
├── .env.example       # 配置模板
└── .gitignore
```

## DNS 管理

```bash
bash dns.sh list happy-token.cn         # 列出记录
bash dns.sh set happy-code.cn A @ <IP>  # 设置记录
bash dns.sh sync-hk happy-token.cn      # 一键同步到 hk
bash dns.sh verify happy-code.cn        # 验证解析
```

> GoDaddy API 在 .env 中配置 `GODADDY_API_KEY` / `GODADDY_API_SECRET`。  
> 如果直连不通，先 `export https_proxy=http://127.0.0.1:7897`。

## 许可证

MIT
