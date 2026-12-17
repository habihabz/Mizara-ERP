# Deploying Mizara ERP to an Ubuntu VPS

Layout on the server: Nginx (80/443, Let's Encrypt) `erp.mizarafancy.com` → Kestrel `127.0.0.1:5010` (systemd `mizara-erp`) → SQL Server 2025 Express in Docker container `mssql` on `127.0.0.1:1434` (data in `/var/opt/mssql`).
The .NET app also serves the Angular SPA from `wwwroot`.

**The VPS is shared with EduApp.** Don't touch these: Nginx sites `default` (IP 200.97.161.59) and `eduapp` (`eduapp.mizarafancy.com`, from `nginx-eduapp.conf`), `edu-app-api` service on port 5000, `/var/www/EduApp`, and Docker container `sqlserver` (port 1433, data in `/opt/mssql/data`).

Nginx sites on this VPS: `mizara-erp` → erp.mizarafancy.com · `mizara-website` → mizarafancy.com + www · `eduapp` → eduapp.mizarafancy.com · `default` → http://200.97.161.59 (EduApp). Ubuntu 26.04 offers only the .NET 10 runtime.

| Path | What |
| :--- | :--- |
| `/var/www/mizara-erp` | App (replaced on every deploy; previous one kept as `.prev`) |
| `/etc/mizara/mizara.env` | Production settings and secrets (from `mizara.env.example`) |
| `/var/mizara/attachments` | Uploaded files (`ConnectionStrings__FileLocation`) |
| `/var/mizara/backups` | `.bak` files to restore |

## First time
1. **DNS**: point an `A` record for your domain at the VPS IP. Wait until `nslookup <domain>` returns that IP.
2. **Frontend URL**: set `serverHostAddress: 'https://<domain>'` in `mizara-erp.client/src/environments/environment.prod.ts` and `defaultProductionUrl` in the Flutter `api_constants.dart`.
3. **Copy the scripts** to the VPS and run the setup (asks for the SQL Server edition and SA password):
   ```powershell
   scp -r deploy root@<ip>:/root/mizara-deploy
   ssh root@<ip> "cd /root/mizara-deploy && DOMAIN=<domain> EMAIL=<you@mail> bash setup-vps.sh"
   ```
4. **Database**: on your PC, `BACKUP DATABASE [mizara-erp] TO DISK = N'C:\temp\mizara-erp.bak' WITH COPY_ONLY, INIT`, then:
   ```powershell
   scp C:\temp\mizara-erp.bak root@<ip>:/var/mizara/backups/
   ssh root@<ip> "cd /root/mizara-deploy && SA_PASSWORD='...' APP_DB_PASSWORD='...' bash restore-db.sh /var/mizara/backups/mizara-erp.bak"
   ```
5. **Secrets**: `ssh root@<ip> nano /etc/mizara/mizara.env`. Set `Jwt__Key` (`openssl rand -base64 48`), the DB password from step 4, `MobileApp__ApiKey` (same as the Flutter app), OpenAI and SMTP.
6. **Deploy**: `.\deploy\publish.ps1 -Server root@<ip>`

## Every update
`.\deploy\publish.ps1 -Server root@<ip>`. Run any new `db/*.sql` scripts with `sqlcmd -S localhost -U sa -C -d mizara-erp -i <file>`.

Mobile version for phones (the staff Flutter app built for the browser, at `https://<erp domain>/m/`):
`.\deploy\publish-mobile-web.ps1 -Server root@<ip>`. One-time nginx setup: copy `nginx-mizara-mobile-map.conf` to
`/etc/nginx/conf.d/mizara-mobile-map.conf` and `nginx-mizara-mobile.conf` to `/etc/nginx/snippets/mizara-mobile.conf`,
add `include snippets/mizara-mobile.conf;` to the ERP's HTTPS server block, then `nginx -t && systemctl reload nginx`.
Phones opening the ERP are then sent to `/m/` (see docs/context/mobile.md).

## Troubleshooting
- Logs: `journalctl -u mizara-erp -f`
- Roll back: `systemctl stop mizara-erp && rm -rf /var/www/mizara-erp && mv /var/www/mizara-erp.prev /var/www/mizara-erp && systemctl start mizara-erp`
- 403 on `/api/*` means the browser origin is not in `AllowedWebOrigins__0`.
- Use SSH keys and turn off root password login (`PasswordAuthentication no` in `/etc/ssh/sshd_config`).
