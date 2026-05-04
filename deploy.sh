#!/usr/bin/env bash
# HappyDeploy — 一键部署 Ali 服务器
#
# 用法:
#   bash deploy.sh           全量安装/重置（含迁移）
#   bash deploy.sh update    仅更新 HappyToken 二进制 + 配置
#   bash deploy.sh web       仅重新构建并上传营销站静态文件

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[+]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
error() { echo -e "${RED}[x]${NC} $*"; exit 1; }
step()  { echo -e "\n${CYAN}══ $* ══${NC}"; }

MODE="${1:-full}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
REMOTE=ali
REMOTE_DIR=/root/HappyDeploy
HT_LOCAL_DIR=/Users/forever/workspace/HappyConsole
HT_BINARY=/tmp/happytoken-linux
WEBAPP_LOCAL_DIR=/tmp/HappyAPIWeb

# ── 加载 .env ──────────────────────────────────────────────
[[ ! -f "$ENV_FILE" ]] && error ".env 不存在，请先: cp .env.example .env && 填写配置"
# shellcheck source=/dev/null
source "$ENV_FILE"

# ── 自动生成缺失凭证 ────────────────────────────────────────
autofill() {
    local key=$1 cmd=$2
    if [[ -z "${!key:-}" ]]; then
        local val; val=$(eval "$cmd")
        # 写入 .env
        if grep -q "^${key}=" "$ENV_FILE"; then
            sed -i '' "s|^${key}=.*|${key}=${val}|" "$ENV_FILE"
        else
            echo "${key}=${val}" >> "$ENV_FILE"
        fi
        export "${key}=${val}"
        info "自动生成 ${key}"
    fi
}

autofill HT_DB_PASSWORD "openssl rand -hex 24"
autofill HT_JWT_SECRET  "openssl rand -hex 32"
autofill HT_TOTP_KEY    "openssl rand -hex 32"
source "$ENV_FILE"

# ── 校验必填项 ──────────────────────────────────────────────
for v in SERVER_IP UUID PRIVATE_KEY PUBLIC_KEY SHORT_ID XRAY_PORT \
          DOMAIN API_DOMAIN HT_ADMIN_EMAIL HT_DB_PASSWORD HT_JWT_SECRET HT_TOTP_KEY \
          SOCKS_USER SOCKS_PASS SOCKS_PORT GITHUB_TOKEN; do
    [[ -z "${!v:-}" ]] && error "缺少必填项: $v（请检查 .env）"
done

# ── 编译 HappyToken ─────────────────────────────────────────
build_happytoken() {
    step "编译 HappyToken"
    [[ ! -d "$HT_LOCAL_DIR" ]] && error "HappyToken 本地仓库不存在: $HT_LOCAL_DIR"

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

# ── 构建营销站（本地，rsync 上传） ─────────────────────────
build_webapp() {
    step "构建营销站"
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
    info "安装依赖并构建..."
    (cd "$WEBAPP_LOCAL_DIR" && pnpm install --frozen-lockfile --silent && pnpm run build)
    info "构建完成: $WEBAPP_LOCAL_DIR/out ($(du -sh "$WEBAPP_LOCAL_DIR/out" | cut -f1))"
}

# ── 上传营销站静态文件 ──────────────────────────────────────
upload_webapp() {
    step "上传营销站"
    ssh "$REMOTE" "mkdir -p /var/www/happy-token/out"
    rsync -az --delete "${WEBAPP_LOCAL_DIR}/out/" "${REMOTE}:/var/www/happy-token/out/"
    info "营销站上传完成"
}

# ── 上传文件到服务器 ─────────────────────────────────────────
upload() {
    step "上传文件"
    ssh "$REMOTE" "mkdir -p ${REMOTE_DIR}/{config,scripts}"
    rsync -az "${SCRIPT_DIR}/config/"   "${REMOTE}:${REMOTE_DIR}/config/"
    rsync -az "${SCRIPT_DIR}/scripts/"  "${REMOTE}:${REMOTE_DIR}/scripts/"
    rsync -az "$HT_BINARY"              "${REMOTE}:${REMOTE_DIR}/happytoken-linux"
    ssh "$REMOTE" "chmod +x ${REMOTE_DIR}/scripts/*.sh ${REMOTE_DIR}/happytoken-linux"
    info "文件上传完成"
}

# ══════════════════════════════════════════════════════════════
# 服务器端脚本（heredoc，通过 ssh 执行）
# ══════════════════════════════════════════════════════════════
remote_full() {
ssh "$REMOTE" bash << ENDSSH
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "\${GREEN}[+]\${NC} \$*"; }
warn()  { echo -e "\${YELLOW}[!]\${NC} \$*"; }
error() { echo -e "\${RED}[x]\${NC} \$*"; exit 1; }

# ── 变量（从本地 .env 注入） ────────────────────────────────
SERVER_IP="${SERVER_IP}"
XRAY_PORT="${XRAY_PORT}"
UUID="${UUID}"
PRIVATE_KEY="${PRIVATE_KEY}"
PUBLIC_KEY="${PUBLIC_KEY}"
SHORT_ID="${SHORT_ID}"
SNI="${SNI}"
FINGERPRINT="${FINGERPRINT:-chrome}"
NODE_NAME="${NODE_NAME:-Ali-VLESS-Reality}"
SOCKS_USER="${SOCKS_USER}"
SOCKS_PASS="${SOCKS_PASS}"
SOCKS_PORT="${SOCKS_PORT}"
DOMAIN="${DOMAIN}"
API_DOMAIN="${API_DOMAIN}"
HT_DB_PASSWORD="${HT_DB_PASSWORD}"
HT_ADMIN_EMAIL="${HT_ADMIN_EMAIL}"
HT_JWT_SECRET="${HT_JWT_SECRET}"
HT_TOTP_KEY="${HT_TOTP_KEY}"
REMOTE_DIR="${REMOTE_DIR}"

# ── 1. 系统依赖 ─────────────────────────────────────────────
info "安装系统依赖..."
apt-get update -qq
apt-get install -y -qq curl wget unzip gnupg lsb-release openssl ca-certificates

# ── 2. Xray ────────────────────────────────────────────────
info "安装/更新 Xray..."
bash <(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh) install
mkdir -p /var/log/xray /usr/local/etc/xray
sed \
    -e "s/__XRAY_PORT__/\${XRAY_PORT}/g" \
    -e "s/__UUID__/\${UUID}/g" \
    -e "s/__SNI__/\${SNI}/g" \
    -e "s/__PRIVATE_KEY__/\${PRIVATE_KEY}/g" \
    -e "s/__SHORT_ID__/\${SHORT_ID}/g" \
    -e "s/__SOCKS_USER__/\${SOCKS_USER}/g" \
    -e "s/__SOCKS_PASS__/\${SOCKS_PASS}/g" \
    -e "s/__SOCKS_PORT__/\${SOCKS_PORT}/g" \
    "\${REMOTE_DIR}/config/xray.json.template" > /usr/local/etc/xray/config.json
systemctl enable xray && systemctl restart xray
systemctl is-active --quiet xray && info "Xray OK" || error "Xray 启动失败"

# ── 3. PostgreSQL ───────────────────────────────────────────
info "安装 PostgreSQL 16..."
if ! command -v psql &>/dev/null; then
    curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
        | gpg --dearmor -o /usr/share/keyrings/postgresql.gpg
    echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] \
https://apt.postgresql.org/pub/repos/apt \$(lsb_release -cs)-pgdg main" \
        > /etc/apt/sources.list.d/pgdg.list
    apt-get update -qq && apt-get install -y -qq postgresql-16
fi
systemctl enable postgresql && systemctl start postgresql

# 创建 happytoken 用户/库（幂等）
sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname='happytoken'" | grep -q 1 \
    || sudo -u postgres psql -c "CREATE USER happytoken WITH PASSWORD '\${HT_DB_PASSWORD}';"
sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='happytoken'" | grep -q 1 \
    || sudo -u postgres psql -c "CREATE DATABASE happytoken OWNER happytoken;"

# 确保权限正确（迁移数据后表可能归属旧用户）
sudo -u postgres psql -d happytoken -c "
    ALTER DATABASE happytoken OWNER TO happytoken;
    GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO happytoken;
    GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO happytoken;
    GRANT ALL PRIVILEGES ON SCHEMA public TO happytoken;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO happytoken;
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO happytoken;
"
# 将所有表/序列所有权转移给 happytoken（迁移库表 owner 可能为旧用户，ALTER TABLE 需要 owner 权限）
sudo -u postgres psql -d happytoken << 'PSQL'
DO $$ DECLARE r RECORD; BEGIN
  FOR r IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
    EXECUTE 'ALTER TABLE ' || quote_ident(r.tablename) || ' OWNER TO happytoken';
  END LOOP;
  FOR r IN SELECT sequence_name FROM information_schema.sequences WHERE sequence_schema = 'public' LOOP
    EXECUTE 'ALTER SEQUENCE ' || quote_ident(r.sequence_name) || ' OWNER TO happytoken';
  END LOOP;
END $$;
PSQL

# 迁移 sub2api → happytoken（若旧库存在）
if sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='sub2api'" | grep -q 1; then
    warn "迁移 sub2api 数据库..."
    sudo -u postgres pg_dump sub2api | sudo -u postgres psql -d happytoken
    sudo -u postgres psql -c "DROP DATABASE sub2api;" || true
    sudo -u postgres psql -c "DROP USER sub2api;" || true
    info "数据库迁移完成"
fi
info "PostgreSQL OK"

# ── 4. Redis ────────────────────────────────────────────────
info "安装 Redis..."
apt-get install -y -qq redis-server
systemctl enable redis-server && systemctl start redis-server
info "Redis OK"

# ── 5. Caddy ────────────────────────────────────────────────
info "安装 Caddy..."
if ! command -v caddy &>/dev/null; then
    curl -fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key \
        | gpg --dearmor -o /usr/share/keyrings/caddy.gpg
    echo "deb [signed-by=/usr/share/keyrings/caddy.gpg] \
https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" \
        > /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -qq && apt-get install -y -qq caddy
fi
sed \
    -e "s/__DOMAIN__/\${DOMAIN}/g" \
    -e "s/__API_DOMAIN__/\${API_DOMAIN}/g" \
    "\${REMOTE_DIR}/config/Caddyfile.template" > /etc/caddy/Caddyfile
mkdir -p /var/www/happy-token/out
info "营销站目录就绪"
systemctl enable caddy && systemctl restart caddy
systemctl is-active --quiet caddy && info "Caddy OK" || error "Caddy 启动失败"

# ── 5.5. 订阅文件 ──────────────────────────────────────────
info "生成订阅文件..."
mkdir -p /var/www/proxy/sub
VLESS_LINK="vless://\${UUID}@\${SERVER_IP}:\${XRAY_PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=\${SNI}&fp=\${FINGERPRINT}&pbk=\${PUBLIC_KEY}&sid=\${SHORT_ID}&type=tcp&headerType=none#\${NODE_NAME}"
echo "\${VLESS_LINK}" > /var/www/proxy/sub/raw.txt
echo -n "\${VLESS_LINK}" | base64 -w 0 > /var/www/proxy/sub/sub.txt
sed \
    -e "s/__NODE_NAME__/\${NODE_NAME}/g" \
    -e "s/__SERVER_IP__/\${SERVER_IP}/g" \
    -e "s/__XRAY_PORT__/\${XRAY_PORT}/g" \
    -e "s/__UUID__/\${UUID}/g" \
    -e "s/__PUBLIC_KEY__/\${PUBLIC_KEY}/g" \
    -e "s/__SHORT_ID__/\${SHORT_ID}/g" \
    -e "s/__SNI__/\${SNI}/g" \
    -e "s/__FINGERPRINT__/\${FINGERPRINT}/g" \
    "\${REMOTE_DIR}/config/clash.yaml.template" > /var/www/proxy/sub/clash.yaml
info "订阅文件已生成: raw.txt / sub.txt / clash.yaml"

# ── 6. HappyToken 二进制 ────────────────────────────────────
info "部署 HappyToken..."

# 停旧服务（sub2api 和 happytoken）
systemctl stop sub2api happytoken 2>/dev/null || true

# 迁移目录 sub2api → happytoken（若旧目录存在）
if [[ -d /root/workspace/sub2api && ! -d /root/workspace/happytoken ]]; then
    mv /root/workspace/sub2api /root/workspace/happytoken
    info "目录迁移: sub2api → happytoken"
fi
mkdir -p /root/workspace/happytoken/data

cp "\${REMOTE_DIR}/happytoken-linux" /root/workspace/happytoken/happytoken
chmod +x /root/workspace/happytoken/happytoken

sed \
    -e "s/__HT_DB_PASSWORD__/\${HT_DB_PASSWORD}/g" \
    -e "s/__HT_ADMIN_EMAIL__/\${HT_ADMIN_EMAIL}/g" \
    -e "s/__HT_JWT_SECRET__/\${HT_JWT_SECRET}/g" \
    -e "s/__HT_TOTP_KEY__/\${HT_TOTP_KEY}/g" \
    "\${REMOTE_DIR}/config/happytoken.service.template" \
    > /etc/systemd/system/happytoken.service

systemctl daemon-reload
systemctl enable happytoken && systemctl restart happytoken
systemctl is-active --quiet happytoken && info "HappyToken OK" || error "HappyToken 启动失败"

# ── 7. 清理旧资源 ───────────────────────────────────────────
info "清理旧资源..."
systemctl disable sub2api 2>/dev/null || true
rm -f /etc/systemd/system/sub2api.service
systemctl daemon-reload

# 清理 Docker
if command -v docker &>/dev/null; then
    systemctl stop docker containerd 2>/dev/null || true
    systemctl disable docker containerd 2>/dev/null || true
    apt-get remove -y -qq docker-ce docker-ce-cli containerd.io \
        docker-compose-plugin docker-buildx-plugin docker-model-plugin 2>/dev/null || true
    info "Docker 已清理"
fi

# 清理 docker compose 遗留文件
rm -rf /root/workspace/happytoken/deploy

echo ""
info "======================================"
info "  部署完成！"
info "======================================"
echo "  HappyToken:   https://\${API_DOMAIN}"
echo "  VLESS 链接:"
echo "  vless://\${UUID}@\${SERVER_IP:-<IP>}:\${XRAY_PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=\${SNI}&fp=chrome&pbk=${PUBLIC_KEY}&sid=\${SHORT_ID}&type=tcp&headerType=none#${NODE_NAME}"
ENDSSH
}

remote_update() {
ssh "$REMOTE" bash << ENDSSH
set -euo pipefail
HT_TOTP_KEY="${HT_TOTP_KEY}"
REMOTE_DIR="${REMOTE_DIR}"

cp "\${REMOTE_DIR}/happytoken-linux" /root/workspace/happytoken/happytoken
chmod +x /root/workspace/happytoken/happytoken
systemctl restart happytoken
systemctl is-active --quiet happytoken \
    && echo -e "\033[0;32m[+]\033[0m HappyToken 更新完成" \
    || { echo -e "\033[0;31m[x]\033[0m 启动失败"; journalctl -u happytoken -n 20 --no-pager; exit 1; }
ENDSSH
}

# ── 主流程 ──────────────────────────────────────────────────
if [[ "$MODE" == "update" ]]; then
    step "更新模式"
    build_happytoken
    upload
    remote_update
elif [[ "$MODE" == "web" ]]; then
    step "更新营销站"
    build_webapp
    upload_webapp
    ssh "$REMOTE" "systemctl reload caddy 2>/dev/null || systemctl restart caddy"
    info "营销站已更新"
else
    step "全量部署模式"
    build_happytoken
    build_webapp
    upload
    upload_webapp
    remote_full
fi
