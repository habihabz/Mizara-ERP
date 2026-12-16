#!/usr/bin/env bash
# One-time setup of a fresh Ubuntu 22.04 / 24.04 VPS for Mizara ERP.
# Installs: ASP.NET Core 8 runtime, SQL Server 2022 + sqlcmd, Nginx, Certbot, UFW.
# Usage (as root):  DOMAIN=erp.example.com EMAIL=you@example.com bash setup-vps.sh
set -euo pipefail

: "${DOMAIN:?Set DOMAIN, e.g. DOMAIN=erp.example.com}"
: "${EMAIL:?Set EMAIL for Let's Encrypt notices}"

APP_DIR=/var/www/mizara-erp
DATA_DIR=/var/mizara
APP_USER=mizara
. /etc/os-release
echo ">> Ubuntu $VERSION_ID, domain $DOMAIN"

apt-get update
apt-get install -y curl gnupg ca-certificates software-properties-common unzip nginx ufw certbot python3-certbot-nginx

# --- .NET: take it from Ubuntu's own feed; stop the Microsoft repo from shadowing it ---
mkdir -p /etc/apt/preferences.d
cat > /etc/apt/preferences.d/dotnet-ubuntu-only <<'EOF'
Package: dotnet* aspnet* netstandard*
Pin: origin "packages.microsoft.com"
Pin-Priority: -10
EOF

# --- Microsoft repos for SQL Server 2022 and mssql-tools18 ---
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o /usr/share/keyrings/microsoft-prod.gpg
curl -fsSL "https://packages.microsoft.com/config/ubuntu/${VERSION_ID}/mssql-server-2022.list" \
  | sed -E 's#^deb (\[[^]]*\] )?#deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] #' \
  > /etc/apt/sources.list.d/mssql-server-2022.list
curl -fsSL "https://packages.microsoft.com/config/ubuntu/${VERSION_ID}/prod.list" \
  | sed -E 's#^deb (\[[^]]*\] )?#deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] #' \
  > /etc/apt/sources.list.d/mssql-release.list
apt-get update

apt-get install -y aspnetcore-runtime-10.0
apt-get install -y mssql-server
ACCEPT_EULA=Y apt-get install -y mssql-tools18 unixodbc-dev
grep -q mssql-tools18 /etc/profile.d/mssql.sh 2>/dev/null || echo 'export PATH="$PATH:/opt/mssql-tools18/bin"' > /etc/profile.d/mssql.sh

if ! systemctl is-active --quiet mssql-server || [ ! -f /var/opt/mssql/mssql.conf ]; then
  echo ">> Configure SQL Server now: choose edition (Express = free, 10 GB/db limit) and set the SA password."
  /opt/mssql/bin/mssql-conf setup
fi
# SQL Server only listens for local connections from the app; never open 1433 in the firewall.

# --- App user and folders ---
id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin "$APP_USER"
mkdir -p "$APP_DIR" "$DATA_DIR/attachments" "$DATA_DIR/backups" /etc/mizara
chown -R "$APP_USER:$APP_USER" "$APP_DIR" "$DATA_DIR/attachments"
chown mssql:mssql "$DATA_DIR/backups"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ ! -f /etc/mizara/mizara.env ]; then
  sed "s#erp.example.com#${DOMAIN}#g" "$SCRIPT_DIR/mizara.env.example" > /etc/mizara/mizara.env
  echo ">> Created /etc/mizara/mizara.env: fill in the secrets before starting the app."
fi
chown root:"$APP_USER" /etc/mizara/mizara.env
chmod 640 /etc/mizara/mizara.env

# --- systemd service ---
cp "$SCRIPT_DIR/mizara-erp.service" /etc/systemd/system/mizara-erp.service
systemctl daemon-reload
systemctl enable mizara-erp

# --- Nginx + HTTPS ---
sed "s#erp.example.com#${DOMAIN}#g" "$SCRIPT_DIR/nginx-mizara.conf" > /etc/nginx/sites-available/mizara-erp
ln -sf /etc/nginx/sites-available/mizara-erp /etc/nginx/sites-enabled/mizara-erp
rm -f /etc/nginx/sites-enabled/default
nginx -t && systemctl reload nginx

ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable

echo ">> Requesting the HTTPS certificate (DNS A record for $DOMAIN must already point at this server)"
certbot --nginx -d "$DOMAIN" -m "$EMAIL" --agree-tos --redirect --non-interactive

echo
echo "Done. Next: restore the database (restore-db.sh), fill /etc/mizara/mizara.env, then run publish.ps1 from your PC."
