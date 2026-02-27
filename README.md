# MiroTalk P2P — Self-Hosted Setup

Self-hosting guide for [MiroTalk P2P](https://github.com/miroslavpejic85/mirotalk) — open-source WebRTC peer-to-peer video conferencing.

## Requirements

| Component | Minimum |
|-----------|---------|
| OS        | Ubuntu 22.04 / Debian 12 |
| RAM       | 1 GB    |
| CPU       | 1 vCPU  |
| Disk      | 10 GB   |
| Network   | Public IP, ports 80 and 443 open |

DNS: point an **A record** for your domain to the server IP before running the script.

## Quick install (one command)

```bash
curl -fsSL https://raw.githubusercontent.com/suenot/p2p-mirotalk/main/install.sh | \
  bash -s -- p2p.example.com admin@example.com
```

Or clone and run locally:

```bash
git clone https://github.com/suenot/p2p-mirotalk.git
cd p2p-mirotalk
bash install.sh p2p.example.com admin@example.com
```

The script will:
1. Install Docker, nginx, certbot
2. Configure firewall (ufw): open 22, 80, 443
3. Create `/opt/mirotalk-p2p/.env` with secure random secrets
4. Obtain a Let's Encrypt SSL certificate (auto-renewed)
5. Configure nginx as HTTPS reverse proxy
6. Pull and start the `mirotalk/p2p` Docker image

After ~2 minutes your instance will be live at `https://p2p.example.com`.

---

## Manual setup (step by step)

### 1. Install dependencies

```bash
apt-get update && apt-get install -y nginx certbot python3-certbot-nginx

# Docker
curl -fsSL https://get.docker.com | sh
```

### 2. Create working directory

```bash
mkdir -p /opt/mirotalk-p2p
cd /opt/mirotalk-p2p
```

### 3. Configure environment

```bash
cp .env.example .env
nano .env          # set your domain, secrets, TURN credentials
```

Key variables to change:

| Variable | Description |
|----------|-------------|
| `JWT_KEY` | Random secret for JWT tokens |
| `API_KEY_SECRET` | Secret for API calls |
| `HOST_USERS` | Admin credentials (if `HOST_PROTECTED=true`) |
| `TURN_SERVER_URL` / `_USERNAME` / `_CREDENTIAL` | TURN server |
| `TZ` | Timezone, e.g. `Europe/Moscow` |

### 4. docker-compose.yml

```yaml
services:
  mirotalk:
    image: mirotalk/p2p:latest
    container_name: mirotalk
    hostname: mirotalk
    volumes:
      - .env:/src/.env:ro
    restart: unless-stopped
    ports:
      - '127.0.0.1:3000:3000'
```

### 5. SSL certificate

```bash
# Point A record to your server first, then:
certbot certonly --nginx -d p2p.example.com --email admin@example.com --agree-tos
```

### 6. nginx reverse proxy

Use the provided template:

```bash
export DOMAIN=p2p.example.com PORT=3000
envsubst '${DOMAIN} ${PORT}' < nginx.conf.template \
  > /etc/nginx/sites-available/${DOMAIN}
ln -sf /etc/nginx/sites-available/${DOMAIN} /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
```

Or copy `nginx.conf.template`, replace `${DOMAIN}` and `${PORT}` manually, and save to `/etc/nginx/sites-available/`.

### 7. Start MiroTalk

```bash
docker compose up -d
```

---

## Management

```bash
cd /opt/mirotalk-p2p

docker compose ps              # status
docker compose logs -f         # live logs
docker compose restart         # restart
docker compose down            # stop
docker compose up -d           # start

bash update.sh                 # pull latest image and restart
```

---

## Update

```bash
cd /opt/mirotalk-p2p
bash update.sh
```

Or manually:

```bash
docker compose pull
docker compose up -d
```

---

## Enable host protection (optional)

To require a password before joining any room, edit `.env`:

```env
HOST_PROTECTED=true
HOST_USERS='[{"username": "admin", "password": "your_strong_password"}]'
```

Then restart:

```bash
docker compose restart
```

---

## TURN server (recommended for production)

The default TURN credentials are public/shared and may be unreliable. For production, run your own [coturn](https://github.com/coturn/coturn) server and update `.env`:

```env
TURN_SERVER_URL=turn:turn.your-server.com:443
TURN_SERVER_USERNAME=your_user
TURN_SERVER_CREDENTIAL=your_password
```

See: [MiroTalk coturn setup guide](https://github.com/miroslavpejic85/mirotalk/blob/master/docs/coturn.md)

---

## SSL renewal

Certbot installs a systemd timer that renews certificates automatically. Check it:

```bash
systemctl status certbot.timer
certbot renew --dry-run
```

---

## Files

| File | Description |
|------|-------------|
| `install.sh` | Automated install script |
| `update.sh` | Update to latest Docker image |
| `.env.example` | Environment variables template |
| `docker-compose.yml` | Docker Compose config |
| `nginx.conf.template` | nginx reverse proxy template |

---

## Links

- [MiroTalk P2P GitHub](https://github.com/miroslavpejic85/mirotalk)
- [Official self-hosting docs](https://docs.mirotalk.com/mirotalk-p2p/self-hosting/)
- [Docker Hub image](https://hub.docker.com/r/mirotalk/p2p)
- [coturn setup](https://github.com/miroslavpejic85/mirotalk/blob/master/docs/coturn.md)
