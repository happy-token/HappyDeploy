#!/usr/bin/env bash
# 查看 Ali 服务器所有服务状态

GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'
check() { "$@" &>/dev/null && echo -e "${GREEN}[✓]${NC} $1" || echo -e "${RED}[✗]${NC} $1"; }

echo "=== 服务状态 ==="
check Xray        systemctl is-active --quiet xray
check Caddy       systemctl is-active --quiet caddy
check PostgreSQL  systemctl is-active --quiet postgresql
check Redis       systemctl is-active --quiet redis-server
check HappyToken  systemctl is-active --quiet happytoken

echo ""
echo "=== 端口监听 ==="
ss -tlnp | grep -E ':8443|:8081|:5432|:6379|:80\b|:443\b' || echo "(无匹配)"

echo ""
echo "=== HappyToken 最近日志 ==="
journalctl -u happytoken -n 5 --no-pager 2>/dev/null || true
