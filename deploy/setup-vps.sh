#!/usr/bin/env bash
# Provisioning for a Hostinger VPS (Ubuntu 24.04) running Docker.
# Idempotent: safe to re-run after editing .env or pulling new code.
# Coexists with other apps on the box: does not touch existing nginx sites,
# firewall rules for other services, or other Docker projects.
#
# Usage (as root):
#   DOMAIN=vidrohianand.com CERTBOT_EMAIL=you@example.com bash deploy/setup-vps.sh
#
# Optional: APP_PORT=3002 (host port bound on 127.0.0.1, proxied by nginx).
#
# What it does:
#   1. installs git, docker + compose plugin, nginx, certbot
#   2. clones/updates the repo into /opt/vidrohi-anand
#   3. creates /opt/vidrohi-anand/.env from .env.example if missing, then stops
#      so you can fill in secrets and re-run
#   4. builds and starts the container (docker compose up -d --build)
#   5. configures nginx reverse proxy + Let's Encrypt certificate for $DOMAIN and www.$DOMAIN
#   6. installs the daily gold/silver cron replacement (02:30 UTC = 8:00 AM IST)

set -euo pipefail

DOMAIN="${DOMAIN:-vidrohianand.com}"
CERTBOT_EMAIL="${CERTBOT_EMAIL:-}"
APP_PORT="${APP_PORT:-3002}"
REPO_URL="${REPO_URL:-https://github.com/clicknify-commits/vidrohi-anand.git}"
APP_DIR="/opt/vidrohi-anand"

if [[ $EUID -ne 0 ]]; then echo "Run as root."; exit 1; fi
export APP_PORT

echo "==> 1/6 Installing packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq git curl ca-certificates nginx certbot python3-certbot-nginx >/dev/null
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sh >/dev/null
fi

echo "==> 2/6 Fetching code into ${APP_DIR}"
if [[ -d "${APP_DIR}/.git" ]]; then
  git -C "${APP_DIR}" pull --ff-only
else
  git clone "${REPO_URL}" "${APP_DIR}"
fi
cd "${APP_DIR}"

echo "==> 3/6 Checking .env"
if [[ ! -f .env ]]; then
  cp .env.example .env
  chmod 600 .env
  cat <<EOF

  .env was just created from .env.example. Fill in the real values, then re-run:

      nano ${APP_DIR}/.env
      DOMAIN=${DOMAIN} CERTBOT_EMAIL=${CERTBOT_EMAIL} bash ${APP_DIR}/deploy/setup-vps.sh

  Required: NEXT_PUBLIC_SITE_URL=https://${DOMAIN}, Supabase URL + anon key,
  the five INDIAN_* / GOLD_API_KEY values, and CRON_SECRET (any long random string).
EOF
  exit 0
fi
chmod 600 .env
if grep -qE 'PASTE_HERE|YOUR-PROJECT|eyJ\.\.\.' .env; then
  echo "ERROR: .env still has placeholder values. Edit ${APP_DIR}/.env first." >&2
  exit 1
fi

echo "==> 4/6 Building and starting container on 127.0.0.1:${APP_PORT}"
docker compose up -d --build

echo "==> 5/6 Configuring nginx + HTTPS for ${DOMAIN}"
sed -e "s/__DOMAIN__/${DOMAIN}/g" -e "s/__APP_PORT__/${APP_PORT}/g" \
  deploy/nginx.conf > /etc/nginx/sites-available/vidrohi-anand
ln -sf /etc/nginx/sites-available/vidrohi-anand /etc/nginx/sites-enabled/vidrohi-anand
nginx -t
systemctl reload nginx

if [[ -n "${CERTBOT_EMAIL}" ]]; then
  if [[ ! -d "/etc/letsencrypt/live/${DOMAIN}" ]]; then
    certbot --nginx -n --agree-tos -m "${CERTBOT_EMAIL}" --redirect \
      -d "${DOMAIN}" -d "www.${DOMAIN}" \
      || echo "certbot failed - check that DNS A records for ${DOMAIN} and www point to this server, then re-run this script"
  fi
else
  echo "CERTBOT_EMAIL not set - skipping HTTPS. Run manually: certbot --nginx -d ${DOMAIN} -d www.${DOMAIN}"
fi

echo "==> 6/6 Installing daily gold/silver cron"
install -m 700 deploy/run-gold-cron.sh /usr/local/bin/vidrohi-gold-cron.sh
SITE_URL_VALUE="$(grep -E '^NEXT_PUBLIC_SITE_URL=' .env | cut -d= -f2- | tr -d '\r')"
CRON_SECRET_VALUE="$(grep -E '^CRON_SECRET=' .env | cut -d= -f2- | tr -d '\r')"
( umask 077; cat > /etc/vidrohi-cron.env <<EOF
CRON_SECRET=${CRON_SECRET_VALUE}
SITE_URL=${SITE_URL_VALUE}
EOF
)
chmod 600 /etc/vidrohi-cron.env
( crontab -l 2>/dev/null | grep -v 'vidrohi-gold-cron.sh' || true; \
  echo '30 2 * * * /usr/local/bin/vidrohi-gold-cron.sh >> /var/log/vidrohi-gold-cron.log 2>&1' ) | crontab -

# Only add firewall rules if ufw is already active; never enable/change policy
# on a shared server that may have other services listening.
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
  ufw allow OpenSSH >/dev/null || true
  ufw allow 'Nginx Full' >/dev/null || true
fi

echo
echo "Done. Verify:"
echo "  curl -I https://${DOMAIN}"
echo "  docker compose -f ${APP_DIR}/docker-compose.yml ps"
echo "  /usr/local/bin/vidrohi-gold-cron.sh"
