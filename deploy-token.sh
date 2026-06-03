#!/usr/bin/env bash
# HappyDeploy — 部署 HappyConsole + HappyAPIWeb 到 hk 服务器
#
# 用法:
#   bash deploy-token.sh           全量部署（后端 + 前端）
#   bash deploy-token.sh console    仅部署 HappyConsole（Go 后端）
#   bash deploy-token.sh web        仅部署 HappyAPIWeb（营销站）

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[+]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
error() { echo -e "${RED}[x]${NC} $*"; exit 1; }
step()  { echo -e "\n${CYAN}══ $* ══${NC}"; }

MODE="${1:-full}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"

# ── 服务器参数（从 .env 加载，有默认值） ─────────────────────
REMOTE="${HK_SSH:-hk}"
REMOTE_IP="${HK_IP:-64.90.6.33}"
HK_SOURCE_DIR=/data/source

# ── 本地路径 ──────────────────────────────────────────────
HT_LOCAL_DIR=/Users/forever/workspace/HappyConsole
HT_BINARY=/tmp/happytoken-linux
WEBAPP_LOCAL_DIR=/tmp/HappyAPIWeb

# ── 加载 .env ──────────────────────────────────────────────
[[ ! -f "$ENV_FILE" ]] && error ".env 不存在，请先: cp .env.example .env && 填写配置"
source "$ENV_FILE"
[[ -z "${GITHUB_TOKEN:-}" ]] && error "缺少 GITHUB_TOKEN"

# ── console 模式需要后端配置 ─────────────────────────────
if [[ "$MODE" == "console" || "$MODE" == "full" ]]; then
    for v in HT_ADMIN_EMAIL HT_ADMIN_PASSWORD HT_DB_PASSWORD HT_JWT_SECRET HT_TOTP_KEY; do
        [[ -z "${!v:-}" ]] && error "缺少 ${v}（console 模式需要，请检查 .env）"
    done
fi

# ══════════════════════════════════════════════════════════════
# 构建 HappyConsole（Go 后端）
# ══════════════════════════════════════════════════════════════
build_console() {
    step "编译 HappyConsole"
    [[ ! -d "$HT_LOCAL_DIR" ]] && error "HappyConsole 本地仓库不存在: $HT_LOCAL_DIR"

    info "拉取最新代码..."
    git -C "$HT_LOCAL_DIR" pull --ff-only

    info "编译前端..."
    (cd "${HT_LOCAL_DIR}/frontend" && pnpm install --frozen-lockfile --silent && pnpm run build)

    info "交叉编译 Go 二进制..."
    VERSION=$(cat "${HT_LOCAL_DIR}/backend/cmd/server/VERSION" 2>/dev/null | tr -d '\r\n' || echo "dev")
    (cd "${HT_LOCAL_DIR}/backend" && \
        CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build \
            -tags embed \
            -ldflags="-s -w -X main.Version=${VERSION}" \
            -trimpath \
            -o "$HT_BINARY" \
            ./cmd/server)

    info "编译完成: $HT_BINARY ($(du -sh "$HT_BINARY" | cut -f1))"
}

# ══════════════════════════════════════════════════════════════
# 构建 HappyAPIWeb（营销站）
# ══════════════════════════════════════════════════════════════
build_webapp() {
    step "构建 HappyAPIWeb"
    local repo_url="https://x-token:${GITHUB_TOKEN}@github.com/happy-token/HappyAPIWeb.git"
    if [[ -d "$WEBAPP_LOCAL_DIR/.git" ]]; then
        info "拉取最新代码..."
        git -C "$WEBAPP_LOCAL_DIR" remote set-url origin "$repo_url"
        git -C "$WEBAPP_LOCAL_DIR" pull --ff-only
    else
        info "克隆仓库..."
        rm -rf "$WEBAPP_LOCAL_DIR"
        git clone "$repo_url" "$WEBAPP_LOCAL_DIR"
    fi
    info "安装依赖并构建 Next.js 静态导出..."
    (cd "$WEBAPP_LOCAL_DIR" && pnpm install --frozen-lockfile --silent && pnpm run build)
    info "构建完成: $WEBAPP_LOCAL_DIR/out ($(du -sh "$WEBAPP_LOCAL_DIR/out" 2>/dev/null | cut -f1 || echo 'ok'))"
}

# ══════════════════════════════════════════════════════════════
# 上传（scp 单文件 / tar 管道传目录，不依赖 rsync）
# ══════════════════════════════════════════════════════════════
upload_file() {
    scp "$1" "${REMOTE}:$2"
}
upload_dir() {
    local src="$1" dst="$2"
    ssh "$REMOTE" "mkdir -p ${dst}"
    (cd "$src" && tar czf - .) | ssh "$REMOTE" "tar xzf - -C ${dst}"
}

upload_console() {
    step "上传 HappyConsole"
    upload_file "$HT_BINARY" "${HK_SOURCE_DIR}/HappyConsole/happytoken-linux"
    ssh "$REMOTE" "chmod +x ${HK_SOURCE_DIR}/HappyConsole/happytoken-linux"

    # 上传后端环境变量（供 sub2api docker compose 使用）
    ssh "$REMOTE" "mkdir -p ${HK_SOURCE_DIR}/HappyConsole"
    cat << EOF | ssh "$REMOTE" "cat > ${HK_SOURCE_DIR}/HappyConsole/.env"
# HappyConsole 后端环境变量（由 deploy-token.sh 自动生成）
ADMIN_EMAIL=${HT_ADMIN_EMAIL:-admin@happy-token.cn}
ADMIN_PASSWORD=${HT_ADMIN_PASSWORD:-}
POSTGRES_PASSWORD=${HT_DB_PASSWORD:-}
JWT_SECRET=${HT_JWT_SECRET:-}
TOTP_ENCRYPTION_KEY=${HT_TOTP_KEY:-}
EOF
    info "HappyConsole 上传完成 → ${REMOTE}:${HK_SOURCE_DIR}/HappyConsole"
}

upload_webapp() {
    step "上传 HappyAPIWeb"
    ssh "$REMOTE" "rm -rf ${HK_SOURCE_DIR}/HappyAPIWeb && mkdir -p ${HK_SOURCE_DIR}/HappyAPIWeb"
    (cd "$WEBAPP_LOCAL_DIR" && tar czf - --exclude='node_modules' --exclude='.git' .) \
        | ssh "$REMOTE" "tar xzf - -C ${HK_SOURCE_DIR}/HappyAPIWeb"
    info "HappyAPIWeb 上传完成 → ${REMOTE}:${HK_SOURCE_DIR}/HappyAPIWeb"
}

# ══════════════════════════════════════════════════════════════
# 主流程
# ══════════════════════════════════════════════════════════════
case "$MODE" in
    console)
        build_console
        upload_console
        info "HappyConsole 部署完成（hk 服务器上 docker compose 负责重启）"
        ;;
    web)
        build_webapp
        upload_webapp
        info "HappyAPIWeb 部署完成（hk 服务器上 docker compose 负责重启）"
        ;;
    full)
        build_console
        build_webapp
        upload_console
        upload_webapp
        info "全量部署完成 → ${REMOTE}:${HK_SOURCE_DIR}"
        ;;
    *)
        error "未知模式: $MODE（可选: full | console | web）"
        ;;
esac
