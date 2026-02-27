#!/bin/bash
# MiroTalk P2P — update to latest Docker image

set -euo pipefail

CYAN='\033[0;36m'
GREEN='\033[0;32m'
NC='\033[0m'

cd "$(dirname "$0")"

echo -e "${CYAN}[INFO]${NC} Pulling latest mirotalk/p2p image..."
docker compose pull

echo -e "${CYAN}[INFO]${NC} Restarting container..."
docker compose up -d

echo -e "${GREEN}[OK]${NC}   MiroTalk updated and restarted"
docker compose ps
