#!/usr/bin/env bash
# Replacement for Vercel Cron (see vercel.json).
# Vercel Cron used to call GET /api/cron/gold-price daily at 02:30 UTC with
# "Authorization: Bearer $CRON_SECRET". On a VPS, cron does the same thing.
#
# Install (as root):
#   install -m 700 deploy/run-gold-cron.sh /usr/local/bin/vidrohi-gold-cron.sh
#   # put CRON_SECRET and SITE_URL in a root-only env file:
#   printf 'CRON_SECRET=...\nSITE_URL=https://vidrohi.example.com\n' > /etc/vidrohi-cron.env
#   chmod 600 /etc/vidrohi-cron.env
#   (crontab -l 2>/dev/null; echo '30 2 * * * /usr/local/bin/vidrohi-gold-cron.sh >> /var/log/vidrohi-gold-cron.log 2>&1') | crontab -
set -euo pipefail

set -a
. /etc/vidrohi-cron.env
set +a

echo "[$(date -u +%FT%TZ)] triggering gold-price cron"
curl -fsS -m 60 \
  -H "Authorization: Bearer ${CRON_SECRET}" \
  "${SITE_URL}/api/cron/gold-price"
echo
