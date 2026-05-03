#!/usr/bin/env bash
# 生成新的 Xray Reality 密钥对 + UUID + ShortId
# 在服务器上运行：bash /root/HappyDeploy/scripts/gen-keys.sh

set -euo pipefail

command -v xray &>/dev/null || { echo "xray 未安装"; exit 1; }

echo "=== 生成新密钥（填入 HappyDeploy/.env）==="
echo ""
KEYPAIR=$(xray x25519)
echo "UUID=$(xray uuid)"
echo "PRIVATE_KEY=$(echo "$KEYPAIR" | awk '/Private/{print $3}')"
echo "PUBLIC_KEY=$(echo "$KEYPAIR"  | awk '/Public/{print $3}')"
echo "SHORT_ID=$(openssl rand -hex 8)"
