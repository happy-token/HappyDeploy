#!/usr/bin/env bash
# deploy-happycode.sh — 部署 HappyCodeWeb 到 Hs 服务器（Docker）
#
# 流程：本地构建 Next.js → rsync out/ + Docker 文件到服务器 → docker compose up
#
# 用法:
#   bash deploy-happycode.sh

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[+]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
error() { echo -e "${RED}[x]${NC} $*"; exit 1; }
step()  { echo -e "\n${CYAN}══ $* ══${NC}"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"

# ── 加载 .env ──────────────────────────────────────────────
[[ ! -f "$ENV_FILE" ]] && error ".env 不存在"
source "$ENV_FILE"
[[ -z "${GITHUB_TOKEN:-}" ]] && error "缺少 GITHUB_TOKEN"
[[ -z "${HAPPYCODE_DOMAIN:-}" ]] && error "缺少 HAPPYCODE_DOMAIN（请添加到 .env）"

# ── 服务器参数（从 .env 加载，有默认值） ─────────────────────
REMOTE="${HS_SSH:-hs}"
REMOTE_IP="${HS_IP:-101.96.195.224}"
HCW_PORT="${HCW_PORT:-8083}"
HCW_REMOTE_DIR=/root/happycodeweb
DNS_SCRIPT="${SCRIPT_DIR}/dns.sh"

HC_LOCAL_DIR=/tmp/HappyCodeWeb
WS_DEPLOY_DIR=/Users/forever/workspace/HappyCodeWeb

# ── 1. 准备源码 + 本地构建 ─────────────────────────────────
step "准备源码并本地构建"
repo_url="https://x-token:${GITHUB_TOKEN}@github.com/happy-token/HappyCodeWeb.git"
if [[ -d "$HC_LOCAL_DIR/.git" ]]; then
    info "拉取最新代码..."
    git -C "$HC_LOCAL_DIR" remote set-url origin "$repo_url"
    git -C "$HC_LOCAL_DIR" pull --ff-only
else
    info "克隆仓库..."
    rm -rf "$HC_LOCAL_DIR"
    git clone "$repo_url" "$HC_LOCAL_DIR"
fi

info "安装依赖并构建 Next.js 静态导出..."
(cd "$HC_LOCAL_DIR" && pnpm install --frozen-lockfile --silent && pnpm run build)
info "构建完成: $HC_LOCAL_DIR/out ($(du -sh "$HC_LOCAL_DIR/out" 2>/dev/null | cut -f1 || echo 'ok'))"

# ── 2. 上传到服务器（源码 + out + Docker 部署文件） ──────
step "上传文件到服务器"
ssh "$REMOTE" "mkdir -p ${HCW_REMOTE_DIR}"

# 上传构建产物 + Docker 部署文件
rsync -az --delete "${HC_LOCAL_DIR}/out/" "${REMOTE}:${HCW_REMOTE_DIR}/out/"

# 上传 Dockerfile / docker-compose.yml（从 workspace 部署目录）
if [[ -f "${WS_DEPLOY_DIR}/Dockerfile" ]]; then
    scp "${WS_DEPLOY_DIR}/Dockerfile" "${REMOTE}:${HCW_REMOTE_DIR}/"
fi
if [[ -f "${WS_DEPLOY_DIR}/docker-compose.yml" ]]; then
    scp "${WS_DEPLOY_DIR}/docker-compose.yml" "${REMOTE}:${HCW_REMOTE_DIR}/"
fi
info "上传完成 → ${REMOTE}:${HCW_REMOTE_DIR}"

# ── 3. 远程：Docker 构建 + Caddy ─────────────────────────
step "远程部署"
ssh "$REMOTE" bash << ENDSSH
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "\${GREEN}[+]\${NC} \$*"; }
error() { echo -e "\${RED}[x]\${NC} \$*"; exit 1; }

HCW_PORT="${HCW_PORT}"
HCW_REMOTE_DIR="${HCW_REMOTE_DIR}"
HAPPYCODE_DOMAIN="${HAPPYCODE_DOMAIN}"

# ── 确保 Docker 可用 ─────────────────────────────────────────
if ! command -v docker &>/dev/null; then
    info "安装 Docker..."
    curl -fsSL https://get.docker.com | sh
fi

# ── 构建并启动 HappyCodeWeb ──────────────────────────────────
info "构建 HappyCodeWeb Docker 镜像..."
cd "\${HCW_REMOTE_DIR}"

# Build the image
docker build -t happycodeweb:latest .

# Stop/remove old container if exists
docker stop happycodeweb 2>/dev/null && docker rm happycodeweb 2>/dev/null || true

# Start new container
docker run -d \
    --name happycodeweb \
    -p "\${HCW_PORT}:80" \
    --restart unless-stopped \
    happycodeweb:latest

info "HappyCodeWeb Docker OK"

# ── 安装并配置 Caddy ─────────────────────────────────────────
info "安装 Caddy..."
if ! command -v caddy &>/dev/null; then
    apt-get update -qq
    apt-get install -y -qq curl gnupg debian-archive-keyring
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key \
        | gpg --dearmor -o /usr/share/keyrings/caddy.gpg
    echo "deb [signed-by=/usr/share/keyrings/caddy.gpg] \
https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" \
        > /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -qq && apt-get install -y -qq caddy
fi

info "配置 Caddy..."
cat > /etc/caddy/Caddyfile << CADDY
# Hs 服务器 Caddy 配置
\${HAPPYCODE_DOMAIN}, www.\${HAPPYCODE_DOMAIN} {
    encode zstd gzip
    reverse_proxy localhost:\${HCW_PORT} {
        header_up X-Real-IP {remote_host}
    }
}
CADDY

systemctl enable caddy && systemctl restart caddy
systemctl is-active --quiet caddy && info "Caddy OK" || error "Caddy 启动失败"

echo ""
info "===================================="
info "  HappyCodeWeb 部署完成！"
info "  https://\${HAPPYCODE_DOMAIN}"
info "===================================="
ENDSSH

# ── 4. DNS 同步 ─────────────────────────────────────────────
step "更新 DNS → hs"
bash "$DNS_SCRIPT" sync-hs "${HAPPYCODE_DOMAIN}"
info "${HAPPYCODE_DOMAIN} DNS 已指向 ${REMOTE_IP}"

step "验证 DNS 解析"
bash "$DNS_SCRIPT" verify "${HAPPYCODE_DOMAIN}" "${REMOTE_IP}" || true

echo ""
info "===================================="
info "  HappyCodeWeb 部署完成！"
info "  https://${HAPPYCODE_DOMAIN}"
info "===================================="
