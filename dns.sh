#!/usr/bin/env bash
# dns.sh — GoDaddy DNS 管理脚本
#
# 用法:
#   bash dns.sh list <domain>                    # 列出所有 DNS 记录
#   bash dns.sh get <domain> <type> [name]       # 获取指定类型/名称的记录
#   bash dns.sh set <domain> <type> <name> <data> [ttl]  # 添加/更新一条记录
#   bash dns.sh delete <domain> <type> <name>    # 删除一条记录
#   bash dns.sh batch <domain> <records-json>    # 批量更新（JSON 数组）
#
# 示例:
#   bash dns.sh list happy-code.cn
#   bash dns.sh get happy-code.cn A @
#   bash dns.sh set happy-code.cn A @ 47.252.72.77 600
#   bash dns.sh set happy-code.cn CNAME www @ 3600
#   bash dns.sh delete happy-code.cn TXT _acme-challenge

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[+]${NC} $*"; }
warn()  { echo -e "${YELLOW}[!]${NC} $*"; }
error() { echo -e "${RED}[x]${NC} $*"; exit 1; }
step()  { echo -e "\n${CYAN}══ $* ══${NC}"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
[[ ! -f "$ENV_FILE" ]] && error ".env 不存在"
source "$ENV_FILE"

API_KEY="${GODADDY_API_KEY:-}"
API_SECRET="${GODADDY_API_SECRET:-}"
[[ -z "$API_KEY" ]] && error "缺少 GODADDY_API_KEY（请添加到 .env）"
[[ -z "$API_SECRET" ]] && error "缺少 GODADDY_API_SECRET（请添加到 .env）"

TX_IP="${TX_IP:-101.42.109.163}"
HS_IP="${HS_IP:-101.96.195.224}"
ALI_IP="${ALI_IP:-47.252.72.77}"

BASE_URL="https://api.godaddy.com/v1"
AUTH="sso-key ${API_KEY}:${API_SECRET}"

# ── list ──────────────────────────────────────────────────────
cmd_list() {
  local domain="${1:?用法: bash dns.sh list <domain>}"
  curl -s -X GET "${BASE_URL}/domains/${domain}/records" \
    -H "Authorization: ${AUTH}" \
    | jq -r '.[] | "\(.type)\t\(.name)\t\(.data)\t\(.ttl)"' \
    | (echo -e "TYPE\tNAME\tDATA\tTTL" && cat) | column -t -s $'\t'
}

# ── get ───────────────────────────────────────────────────────
cmd_get() {
  local domain="${1:?用法: bash dns.sh get <domain> <type> [name]}"
  local type="${2:?用法: bash dns.sh get <domain> <type> [name]}"
  local name="${3:-@}"

  curl -s -X GET "${BASE_URL}/domains/${domain}/records/${type}/${name}" \
    -H "Authorization: ${AUTH}" \
    | jq '.'
}

# ── set ───────────────────────────────────────────────────────
cmd_set() {
  local domain="${1:?用法: bash dns.sh set <domain> <type> <name> <data> [ttl]}"
  local type="${2:?}"
  local name="${3:?}"
  local data="${4:?}"
  local ttl="${5:-600}"

  local payload="[{\"data\":\"${data}\",\"ttl\":${ttl}}]"
  local resp
  resp=$(curl -s -o /dev/null -w "%{http_code}" \
    -X PUT "${BASE_URL}/domains/${domain}/records/${type}/${name}" \
    -H "Authorization: ${AUTH}" \
    -H "Content-Type: application/json" \
    -d "$payload")

  case "$resp" in
    200) info "${type} ${name}.${domain} → ${data} (TTL: ${ttl})" ;;
    *)   error "请求失败，HTTP ${resp}" ;;
  esac
}

# ── delete ────────────────────────────────────────────────────
cmd_delete() {
  local domain="${1:?用法: bash dns.sh delete <domain> <type> <name>}"
  local type="${2:?}"
  local name="${3:?}"

  local resp
  resp=$(curl -s -o /dev/null -w "%{http_code}" \
    -X DELETE "${BASE_URL}/domains/${domain}/records/${type}/${name}" \
    -H "Authorization: ${AUTH}")

  case "$resp" in
    204|200) info "已删除 ${type} ${name}.${domain}" ;;
    *)       error "请求失败，HTTP ${resp}" ;;
  esac
}

# ── batch ─────────────────────────────────────────────────────
cmd_batch() {
  local domain="${1:?用法: bash dns.sh batch <domain> <records-json>}"
  local json="${2:?}"

  local resp
  resp=$(curl -s -o /dev/null -w "%{http_code}" \
    -X PATCH "${BASE_URL}/domains/${domain}/records" \
    -H "Authorization: ${AUTH}" \
    -H "Content-Type: application/json" \
    -d "$json")

  case "$resp" in
    200) info "批量更新完成" ;;
    *)   error "请求失败，HTTP ${resp}" ;;
  esac
}

# ── sync ──────────────────────────────────────────────────────
# 通用同步：设置 A 记录（@）和 CNAME（www → @）
cmd_sync() {
  local domain="${1:?用法: bash dns.sh sync <domain> <ip>}"
  local ip="${2:?}"

  step "同步 ${domain} DNS → ${ip}"

  # A 记录: @ → IP (子域名跟随主域)
  cmd_set "$domain" A @ "$ip" 600

  # API / proxy 子域名 (仅 happy-token.cn — 用 A 记录，Godaddy 不允许 CNAME 与 A 共存)
  if [[ "$domain" == "happy-token.cn" ]]; then
    cmd_set "$domain" A api "$ip" 3600
    cmd_set "$domain" A proxy "$ip" 600
  fi

  # CNAME: www → @
  cmd_set "$domain" CNAME www @ 3600

  info "${domain} DNS 已指向 ${ip}"
}

# ── sync-tx ────────────────────────────────────────────────────
cmd_sync_tx() {
  local domain="${1:?用法: bash dns.sh sync-tx <domain>}"
  cmd_sync "$domain" "$TX_IP"
}

# ── sync-hs ───────────────────────────────────────────────────
cmd_sync_hs() {
  local domain="${1:?用法: bash dns.sh sync-hs <domain>}"
  cmd_sync "$domain" "$HS_IP"
}

# ── sync-ali ──────────────────────────────────────────────────
cmd_sync_ali() {
  local domain="${1:?用法: bash dns.sh sync-ali <domain>}"
  cmd_sync "$domain" "$ALI_IP"
}

# ── verify ────────────────────────────────────────────────────
cmd_verify() {
  local domain="${1:?用法: bash dns.sh verify <domain>}"
  local expected="${2:-}"
  local max_retries=10
  local wait=6

  step "验证 ${domain} DNS 解析..."

  for i in $(seq 1 $max_retries); do
    local result
    result=$(dig +short "$domain" A 2>/dev/null | tail -1)

    if [[ -z "$result" ]]; then
      warn "第 ${i}/${max_retries} 次: 暂无解析结果，${wait}s 后重试..."
      sleep "$wait"
      continue
    fi

    if [[ -n "$expected" ]] && [[ "$result" != "$expected" ]]; then
      warn "第 ${i}/${max_retries} 次: ${domain} → ${result}（期望 ${expected}），${wait}s 后重试..."
      sleep "$wait"
      continue
    fi

    info "${domain} 已解析到 ${result} ✓"
    return 0
  done

  error "${domain} DNS 验证超时（已等待 $((max_retries * wait))s）"
}

# ── 主入口 ────────────────────────────────────────────────────
CMD="${1:-}"
shift || true

case "$CMD" in
  list)     cmd_list "$@" ;;
  get)      cmd_get "$@" ;;
  set)      cmd_set "$@" ;;
  delete)   cmd_delete "$@" ;;
  batch)    cmd_batch "$@" ;;
  sync)     cmd_sync "$@" ;;
  sync-tx)  cmd_sync_tx "$@" ;;
  sync-hs)  cmd_sync_hs "$@" ;;
  sync-ali) cmd_sync_ali "$@" ;;
  verify)   cmd_verify "$@" ;;
  *)
    echo "用法: bash dns.sh {list|get|set|delete|batch|sync|sync-tx|sync-hs|sync-ali|verify} ..."
    echo ""
    echo "  list     <domain>                          列出所有 DNS 记录"
    echo "  get      <domain> <type> [name]             获取记录"
    echo "  set      <domain> <type> <name> <data> [ttl]  添加/更新记录"
    echo "  delete   <domain> <type> <name>             删除记录"
    echo "  batch    <domain> <json-array>              批量更新"
    echo "  sync     <domain> <ip>                      同步域名 A+CNAME 到指定 IP"
    echo "  sync-tx  <domain>                           同步域名到 tx 服务器 IP"
    echo "  sync-hs  <domain>                           同步域名到 hs 服务器 IP"
    echo "  sync-ali <domain>                           同步域名到 ali 服务器 IP"
    echo "  verify   <domain> [expected-ip]             验证 DNS 解析是否生效"
    echo ""
    echo "示例:"
    echo "  bash dns.sh list happy-code.cn"
    echo "  bash dns.sh get happy-code.cn A @"
    echo "  bash dns.sh set happy-code.cn A @ 47.252.72.77 600"
    echo "  bash dns.sh sync-tx happy-token.cn"
    echo "  bash dns.sh sync-hs happy-code.cn"
    echo "  bash dns.sh verify happy-code.cn"
    exit 1
    ;;
esac
