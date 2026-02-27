#!/bin/bash
# =============================================================
# MiroTalk P2P — automated install script
# Usage: bash install.sh <domain> <email>
# Example: bash install.sh p2p.example.com admin@example.com
# =============================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

info()    { echo -e "${CYAN}[INFO]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC}   $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
die()     { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ---------------------
# Arguments
# ---------------------
DOMAIN="${1:-}"
EMAIL="${2:-}"

[[ -z "$DOMAIN" ]] && die "Domain not specified. Usage: bash install.sh <domain> <email>"
[[ -z "$EMAIL" ]]  && die "Email not specified. Usage: bash install.sh <domain> <email>"
[[ "$EUID" -ne 0 ]] && die "Run as root (sudo bash install.sh ...)"

INSTALL_DIR="/opt/mirotalk-p2p"
PORT=3000

# ---------------------
# 1. System packages
# ---------------------
info "Installing system dependencies..."
apt-get update -qq
apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
    nginx \
    certbot \
    python3-certbot-nginx \
    ufw \
    2>&1 | grep -E "^(Setting up|Unpacking|Get:)" || true
success "System packages installed"

# ---------------------
# 2. Docker
# ---------------------
if ! command -v docker &>/dev/null; then
    info "Installing Docker..."
    curl -fsSL https://get.docker.com | sh
    systemctl enable --now docker
    success "Docker installed"
else
    success "Docker already installed: $(docker --version)"
fi

# ---------------------
# 3. Firewall
# ---------------------
info "Configuring firewall..."
ufw allow 22/tcp   comment 'SSH'    2>/dev/null || true
ufw allow 80/tcp   comment 'HTTP'   2>/dev/null || true
ufw allow 443/tcp  comment 'HTTPS'  2>/dev/null || true
ufw --force enable 2>/dev/null || true
success "Firewall configured (22, 80, 443)"

# ---------------------
# 4. Install directory
# ---------------------
info "Creating install directory: $INSTALL_DIR"
mkdir -p "$INSTALL_DIR"
cd "$INSTALL_DIR"

# ---------------------
# 5. .env file
# ---------------------
if [[ ! -f .env ]]; then
    info "Creating .env..."
    cat > .env <<EOF
# ====================================================
# MiroTalk P2P — Environment Configuration
# Domain: ${DOMAIN}
# ====================================================

NODE_ENV=production

HOST=''
PORT=${PORT}

TRUST_PROXY=true
TZ=UTC

# Logs
LOGS_DEBUG=false
LOGS_COLORS=true
LOGS_JSON=false
LOGS_JSON_PRETTY=false

# CORS
CORS_ORIGIN='*'
CORS_METHODS='["GET", "POST"]'

# IP whitelist (disabled)
IP_WHITELIST_ENABLED=false
IP_WHITELIST_ALLOWED='["127.0.0.1", "::1"]'

# Host protection (disabled — enable to require login)
HOST_PROTECTED=false
HOST_USER_AUTH=false
HOST_USERS='[{"username": "admin", "password": "changeme"}]'
HOST_MAX_LOGIN_ATTEMPTS=5
HOST_MIN_LOGIN_BLOCK_TIME=15

# JWT
JWT_KEY=$(openssl rand -hex 32)
JWT_EXP=1h

# Presenters (add usernames that are always treated as host)
PRESENTERS='["admin"]'

# STUN
STUN_SERVER_ENABLED=true
STUN_SERVER_URL=stun:stun.l.google.com:19302

# TURN (replace with your own server for production)
TURN_SERVER_ENABLED=true
TURN_SERVER_URL=turn:a.relay.metered.ca:443
TURN_SERVER_USERNAME=e8dd65b92c62d3e36cafb807
TURN_SERVER_CREDENTIAL=uWdWNmkhvyqTEswO

# API
API_KEY_SECRET=$(openssl rand -hex 24)
API_DISABLED='["token", "meetings"]'

# Room limits
ROOM_MAX_PARTICIPANTS=1000
SHOW_ACTIVE_ROOMS=false

# Survey / redirect (disabled)
SURVEY_ENABLED=false
SURVEY_URL=
REDIRECT_ENABLED=false
REDIRECT_URL=https://${DOMAIN}

# Optional integrations (all disabled by default)
NGROK_ENABLED=false
IP_LOOKUP_ENABLED=false
SENTRY_ENABLED=false
SLACK_ENABLED=false
MATTERMOST_ENABLED=false
CHATGPT_ENABLED=false
EMAIL_ALERT=false
STATS_ENABLED=false
OIDC_ENABLED=false
EOF
    success ".env created"
else
    warn ".env already exists, skipping"
fi

# ---------------------
# 6. docker-compose.yml
# ---------------------
cat > docker-compose.yml <<EOF
services:
  mirotalk:
    image: mirotalk/p2p:latest
    container_name: mirotalk
    hostname: mirotalk
    volumes:
      - .env:/src/.env:ro
    restart: unless-stopped
    ports:
      - '127.0.0.1:${PORT}:${PORT}'
EOF
success "docker-compose.yml created"

# ---------------------
# 7. nginx — temporary HTTP config for certbot
# ---------------------
info "Configuring nginx (HTTP for certbot challenge)..."
cat > /etc/nginx/sites-available/${DOMAIN} <<EOF
server {
    listen 80;
    server_name ${DOMAIN};
    location / { return 200 'ok'; }
}
EOF
ln -sf /etc/nginx/sites-available/${DOMAIN} /etc/nginx/sites-enabled/${DOMAIN}
nginx -t
systemctl reload nginx
success "nginx HTTP config applied"

# ---------------------
# 8. SSL certificate
# ---------------------
info "Obtaining SSL certificate for ${DOMAIN}..."
certbot certonly --nginx \
    -d "${DOMAIN}" \
    --non-interactive \
    --agree-tos \
    --email "${EMAIL}" \
    --redirect
success "SSL certificate obtained"

# ---------------------
# 9. nginx — full HTTPS config
# ---------------------
info "Configuring nginx reverse proxy (HTTPS)..."
cat > /etc/nginx/sites-available/${DOMAIN} <<EOF
server {
    listen 80;
    server_name ${DOMAIN};
    location / {
        return 301 https://\$host\$request_uri;
    }
}

server {
    listen 443 ssl http2;
    server_name ${DOMAIN};

    ssl_certificate     /etc/letsencrypt/live/${DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${DOMAIN}/privkey.pem;
    include             /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam         /etc/letsencrypt/ssl-dhparams.pem;

    location / {
        proxy_pass         http://127.0.0.1:${PORT}/;
        proxy_http_version 1.1;

        proxy_set_header Upgrade    \$http_upgrade;
        proxy_set_header Connection "upgrade";

        proxy_set_header Host              \$host;
        proxy_set_header X-Real-IP         \$remote_addr;
        proxy_set_header X-Forwarded-For   \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;

        proxy_read_timeout 86400;
    }
}
EOF
nginx -t
systemctl reload nginx
success "nginx HTTPS config applied"

# ---------------------
# 10. Start MiroTalk
# ---------------------
info "Pulling and starting MiroTalk P2P..."
docker compose pull
docker compose up -d

# Wait for it to start
sleep 5
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${PORT}/ || echo "000")
if [[ "$HTTP_CODE" == "200" ]]; then
    success "MiroTalk is running (HTTP 200)"
else
    warn "MiroTalk returned HTTP ${HTTP_CODE} — check logs: docker compose logs"
fi

# ---------------------
# Done
# ---------------------
echo ""
echo -e "${GREEN}============================================${NC}"
echo -e "${GREEN}  MiroTalk P2P installed successfully!${NC}"
echo -e "${GREEN}============================================${NC}"
echo ""
echo -e "  URL:       ${CYAN}https://${DOMAIN}${NC}"
echo -e "  Directory: ${CYAN}${INSTALL_DIR}${NC}"
echo ""
echo -e "  Useful commands:"
echo -e "    cd ${INSTALL_DIR}"
echo -e "    docker compose logs -f       # live logs"
echo -e "    docker compose restart       # restart"
echo -e "    docker compose pull && docker compose up -d  # update"
echo ""
echo -e "  SSL auto-renewal is handled by certbot systemd timer."
echo -e "  Check: systemctl status certbot.timer"
echo ""
