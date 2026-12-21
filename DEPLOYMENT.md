# Deployment & hosting migration guide

The site is a standard Next.js 16 (App Router) Node server with Supabase as its
only external stateful dependency. **Supabase stays where it is** — moving hosts
only means running the same app somewhere else with the same environment
variables.

| What | Where it lives | Moves with the app? |
| --- | --- | --- |
| Code | GitHub `clicknify-commits/vidrohi-anand` | re-clone / re-import |
| Database, auth, media storage | Supabase | stays (no action) |
| Secrets / API keys | Vercel env vars (currently) | copy to new host → see `.env.example` |
| Daily gold/silver rate job | Vercel Cron (`vercel.json`) → `GET /api/cron/gold-price` | recreate as cron on VPS |
| Domain | Vercel (or your registrar) | re-point DNS |

All site URLs come from `NEXT_PUBLIC_SITE_URL` — there are no hard-coded
`vercel.app` links in the code, so a new domain needs no code changes.

---

## Option A — Another Vercel account (easiest, ~15 minutes)

The app code needs no changes. Vercel does **not** support transferring a project
directly between two personal (Hobby) accounts. Two supported routes:

### A1. Re-import into the new account (recommended)

1. Give the new Vercel account access to the GitHub repo
   (`clicknify-commits/vidrohi-anand` is public, so the new account can import it
   directly; if it is ever made private, add the new account as a GitHub
   collaborator first).
2. Export the current production env vars from the **old** account:

   ```powershell
   npx vercel login          # old account
   npx vercel link           # link this folder to the old project
   npx vercel env pull .env.production --environment=production
   ```

3. Log in with the **new** account, create the project and push every variable:

   ```powershell
   npx vercel logout
   npx vercel login          # new account
   npx vercel link --yes     # create a new project from this repo
   Get-Content .env.production | ForEach-Object {
     if ($_ -match '^([A-Z0-9_]+)=(.*)$') {
       $matches[2] | npx vercel env add $matches[1] production
     }
   }
   npx vercel --prod
   ```

   Set `NEXT_PUBLIC_SITE_URL` to the final production domain. Do not upload the
   script-only variables (`ADMIN_NEW_PASSWORD`) unless you run admin scripts in
   the cloud.

4. Move the domain: **old project → Settings → Domains → Remove**, then
   **new project → Settings → Domains → Add**. DNS records are usually unchanged
   if the domain already points at Vercel.
5. Delete `vercel.json`? No — keep it, the cron and its `CRON_SECRET` come along
   automatically once `CRON_SECRET` exists in the new project.
6. Once the new deployment is verified, delete the old Vercel project.

### A2. Transfer via a Team

If the destination is a Vercel **Team** you own: old project → **Settings →
Advanced → Transfer Project** → pick the team. Requires the GitHub repo to be
connected in the destination and the project not to be on an active trial.

---

## Option B — Hostinger VPS (recommended Hostinger product)

> **Not shared hosting.** Hostinger's shared/Web Hosting plans and Horizons are
> not a good fit for Next.js 16 SSR (long-running Node process, image
> optimisation, uploads). Use a **VPS** with Ubuntu 24.04: KVM 1 is the minimum,
> **KVM 2 is recommended** so the production build has enough RAM/CPU.

Files in this repo prepared for it:

| File | Purpose |
| --- | --- |
| `Dockerfile`, `docker-compose.yml` | Container build (Next `standalone` output) |
| `deploy/ecosystem.config.cjs` | PM2 alternative to Docker |
| `deploy/nginx.conf` | Reverse proxy + Let's Encrypt support |
| `deploy/run-gold-cron.sh` | Replaces Vercel Cron for `/api/cron/gold-price` |
| `.env.example` | Every variable the app reads |
| `next.config.ts` | Now has `output: "standalone"` (ignored by Vercel) |

### B1. DNS first

The domain is `vidrohianand.com` (DNS is at Hostinger: `ns1/ns2.dns-parking.com`).
In Hostinger hPanel → **Domains → vidrohianand.com → DNS / Nameservers → DNS Zone**:
- A record `@` → your VPS IPv4 (currently `76.76.21.21`, which is Vercel)
- A record `www` → your VPS IPv4 (remove any AAAA record for `www` if present)
- Remove any other Vercel-specific records (e.g. `cname.vercel-dns.com`)

Lower TTL to 300s before the cutover if possible. Keep the old Vercel project
alive until the new host is verified.

### B2. One-command setup (Docker path, recommended)

On a fresh Ubuntu 24.04 VPS (KVM 4 is plenty), as root:

```bash
apt update && apt install -y git
git clone https://github.com/clicknify-commits/vidrohi-anand.git /opt/vidrohi-anand
cd /opt/vidrohi-anand
DOMAIN=vidrohianand.com CERTBOT_EMAIL=you@example.com bash deploy/setup-vps.sh
```

The first run installs Docker/nginx/certbot and creates `/opt/vidrohi-anand/.env`
from `.env.example`, then stops. Edit `.env` with the real values, then run the
same command again — it builds the container, configures nginx + Let's Encrypt
for `vidrohianand.com` and `www.vidrohianand.com`, and installs the daily cron.
Re-running the script later pulls new code and rebuilds.

The manual equivalent follows if you prefer step-by-step control.

### B3. Manual server setup (Ubuntu 24.04, as root)

**Docker path** (simplest, isolated):

```bash
apt update && apt install -y git
curl -fsSL https://get.docker.com | sh          # includes compose plugin
git clone https://github.com/clicknify-commits/vidrohi-anand.git /opt/vidrohi-anand
cd /opt/vidrohi-anand
cp .env.example .env && nano .env                # fill in real values, set NEXT_PUBLIC_SITE_URL
chmod 600 .env
docker compose up -d --build
```

**PM2 path** (no Docker):

```bash
apt update && apt install -y git nginx certbot python3-certbot-nginx curl
curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && apt install -y nodejs
npm i -g pm2
git clone https://github.com/clicknify-commits/vidrohi-anand.git /var/www/vidrohi-anand
cd /var/www/vidrohi-anand
cp .env.example .env && nano .env
npm ci && npm run build
pm2 start deploy/ecosystem.config.cjs && pm2 save && pm2 startup
```

### B4. Nginx + HTTPS (both paths)

The container binds to `127.0.0.1:3002` by default (`APP_PORT` overrides it) so
it does not collide with other apps on ports 3000/3001, and the script leaves
existing nginx sites, Docker projects and firewall rules untouched.

```bash
cp deploy/nginx.conf /etc/nginx/sites-available/vidrohi-anand
sed -i -e 's/__DOMAIN__/YOUR_DOMAIN/g' -e 's/__APP_PORT__/3002/g' /etc/nginx/sites-available/vidrohi-anand
ln -s /etc/nginx/sites-available/vidrohi-anand /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
certbot --nginx -d YOUR_DOMAIN -d www.YOUR_DOMAIN
```

### B5. Daily gold/silver cron

Vercel Cron disappears on a VPS; recreate it:

```bash
install -m 700 deploy/run-gold-cron.sh /usr/local/bin/vidrohi-gold-cron.sh
printf 'CRON_SECRET=THE_SAME_VALUE_AS_IN_ENV\nSITE_URL=https://YOUR_DOMAIN\n' > /etc/vidrohi-cron.env
chmod 600 /etc/vidrohi-cron.env
(crontab -l 2>/dev/null; echo '30 2 * * * /usr/local/bin/vidrohi-gold-cron.sh >> /var/log/vidrohi-gold-cron.log 2>&1') | crontab -
```

Test it manually once: `/usr/local/bin/vidrohi-gold-cron.sh` should print
`{"ok":true,...}`; calling the endpoint without the token must return 401.

---

## Gotchas

- **`NEXT_PUBLIC_*` values are baked in at build time.** Change
  `NEXT_PUBLIC_SITE_URL` / Supabase public keys *before* building, then rebuild
  (`docker compose up -d --build` or `npm run build`). Runtime-only changes to
  those three do nothing.
- **Rebuild after every code change** on a VPS: `git pull && docker compose up -d --build`
  or `git pull && npm ci && npm run build && pm2 reload vidrohi-anand`.
- **Supabase Auth → URL Configuration**: if the domain changes, update Site URL
  and redirect URLs in the Supabase dashboard so admin login keeps working.
- **Admin scripts** (`scripts/*.mjs`) need `SUPABASE_URL`, `SUPABASE_ANON_KEY`
  and `SUPABASE_SERVICE_ROLE_KEY` — run them on your machine with
  `node --env-file=.env scripts/<name>.mjs`, not necessarily on the server.
- **`sharp`** is a native dependency; the Docker image uses Debian (glibc) so the
  prebuilt binary installs cleanly. No extra packages needed.
- **Cron secret**: use a long random value; Vercel sends it automatically, on a
  VPS the script sends it as `Authorization: Bearer`.
- `/api/weather` is called by the browser and has no secret of its own; the
  `INDIAN_*` keys stay server-side.

## Post-migration verification

- [ ] `https://YOUR_DOMAIN/` returns 200 and renders Hindi content
- [ ] `/_next/image` images from `*.supabase.co` load (article images)
- [ ] `/sitemap.xml`, `/rss.xml`, `/news-sitemap.xml` use the new domain
- [ ] `/admin` login works; create/edit/upload/delete an article
- [ ] `/api/cron/gold-price` → 401 without token, `{"ok":true}` with token
- [ ] Gold/silver, weather, fuel, stocks, jobs widgets show data
- [ ] Run `deploy/run-gold-cron.sh` manually (VPS) or check Vercel Cron logs
- [ ] Old host project removed/paused only after everything above passes
