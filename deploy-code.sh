#!/usr/bin/env bash
# deploy-code.sh — 部署 HappyCodeWeb 到 hk 服务器
#
# 用法:
#   bash deploy-code.sh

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

# ── 服务器参数（从 .env 加载，有默认值） ─────────────────────
REMOTE="${HK_SSH:-hk}"
HK_SOURCE_DIR=/data/source
HC_LOCAL_DIR=/tmp/HappyCodeWeb

# ── 构建 ───────────────────────────────────────────────────
step "构建 HappyCodeWeb"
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

# ── 上传（tar 管道，不依赖 rsync） ──────────────────────────
step "上传到 hk 服务器"
ssh "$REMOTE" "rm -rf ${HK_SOURCE_DIR}/HappyCodeWeb && mkdir -p ${HK_SOURCE_DIR}/HappyCodeWeb"
(cd "$HC_LOCAL_DIR" && tar czf - --exclude='node_modules' --exclude='.git' .) \
    | ssh "$REMOTE" "tar xzf - -C ${HK_SOURCE_DIR}/HappyCodeWeb"
info "HappyCodeWeb 上传完成 → ${REMOTE}:${HK_SOURCE_DIR}/HappyCodeWeb"

echo ""
info "===================================="
info "  HappyCodeWeb 部署完成！"
info "  hk 服务器上 docker compose 负责构建和重启"
info "===================================="
