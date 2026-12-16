# Manual install: SQL Server + .NET 10 on Ubuntu (Mizara ERP)

> **Live server (Ubuntu 26.04):** no native SQL Server package exists, so SQL Server 2025 runs in Docker (see README.md). Only the .NET 10 runtime is available there.

Run as `root` (or prefix with `sudo`). This is the manual version of `setup-vps.sh`.

## 0. Check compatibility first
```bash
lsb_release -a        # Ubuntu version
free -h               # RAM
df -h /               # disk
uname -m              # must be x86_64
```
| Item | Requirement |
| :--- | :--- |
| Ubuntu | **22.04 LTS** (safest for SQL Server 2022). 24.04 works only if Microsoft publishes the 24.04 repo in step 2 (the `curl` fails if it doesn't) |
| RAM | 2 GB minimum for SQL Server; **4 GB+** recommended (SQL + .NET + Nginx) |
| Disk | 10 GB free + database size |
| CPU | x86_64 (SQL Server doesn't run on ARM) |
| .NET | ASP.NET Core **10.0** runtime (the app targets `net10.0`; the SDK isn't needed on the server) |

## 1. Base packages
```bash
apt update && apt upgrade -y
apt install -y curl gnupg ca-certificates software-properties-common unzip nginx ufw
timedatectl set-timezone Asia/Dubai     # optional; the app uses dbo.GetGulfTime() anyway
```

## 2. Add the Microsoft package repository
```bash
VER=$(. /etc/os-release && echo $VERSION_ID)     # 22.04 or 24.04
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor -o /usr/share/keyrings/microsoft-prod.gpg

curl -fsSL https://packages.microsoft.com/config/ubuntu/$VER/mssql-server-2022.list \
  | sed -E 's#^deb (\[[^]]*\] )?#deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] #' \
  > /etc/apt/sources.list.d/mssql-server-2022.list

curl -fsSL https://packages.microsoft.com/config/ubuntu/$VER/prod.list \
  | sed -E 's#^deb (\[[^]]*\] )?#deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] #' \
  > /etc/apt/sources.list.d/mssql-release.list
```
**Important:** keep .NET coming from Ubuntu's own repository. Mixing it with Microsoft's copy causes "dotnet not found" or conflicting packages:
```bash
cat > /etc/apt/preferences.d/dotnet-ubuntu-only <<'EOF'
Package: dotnet* aspnet* netstandard*
Pin: origin "packages.microsoft.com"
Pin-Priority: -10
EOF
apt update
```

## 3. Install .NET 10 (ASP.NET Core runtime)
```bash
apt install -y aspnetcore-runtime-10.0
dotnet --list-runtimes        # expect Microsoft.AspNetCore.App 10.0.x and Microsoft.NETCore.App 10.0.x
```

## 4. Install SQL Server 2022
```bash
apt install -y mssql-server
/opt/mssql/bin/mssql-conf setup
#   Edition: 3 = Express (free, 10 GB per database) or 2 = Developer (NOT allowed in production)
#   Set a strong SA password and keep it safe
systemctl status mssql-server --no-pager      # should be "active (running)"
```
Command-line tools (`sqlcmd`):
```bash
ACCEPT_EULA=Y apt install -y mssql-tools18 unixodbc-dev
echo 'export PATH="$PATH:/opt/mssql-tools18/bin"' > /etc/profile.d/mssql.sh
source /etc/profile.d/mssql.sh
sqlcmd -S localhost -U sa -C -Q "SELECT @@VERSION"
```
Optional: cap SQL Server's memory so it leaves room for the app (example: 2 GB):
```bash
/opt/mssql/bin/mssql-conf set memory.memorylimitmb 2048 && systemctl restart mssql-server
```

## 5. Separate folders and a dedicated user
The app runs as its own user `mizara`, not root. Code, settings, uploads and backups each get their own folder, so a redeploy never touches data.
```bash
useradd --system --no-create-home --shell /usr/sbin/nologin mizara

mkdir -p /var/www/mizara-erp          # application files (replaced on each deploy)
mkdir -p /etc/mizara                  # settings and secrets (mizara.env)
mkdir -p /var/mizara/attachments      # uploaded files (kept across deploys)
mkdir -p /var/mizara/backups          # .bak files for restore / nightly backups

chown -R mizara:mizara /var/www/mizara-erp /var/mizara/attachments
chown mssql:mssql /var/mizara/backups         # SQL Server reads/writes .bak here
chmod 750 /etc/mizara
```
| Folder | Owner | Holds |
| :--- | :--- | :--- |
| `/var/www/mizara-erp` | mizara | Published app + Angular `wwwroot` |
| `/etc/mizara/mizara.env` | root:mizara, mode 640 | JWT key, DB connection string, API keys |
| `/var/mizara/attachments` | mizara | Purchase bills and other uploads |
| `/var/mizara/backups` | mssql | Database backups |
| `/var/opt/mssql/data` | mssql | SQL Server data files (created by SQL Server) |

To run a **test copy** beside production later, repeat the same pattern with `-test` names: `/var/www/mizara-erp-test`, `/etc/mizara/mizara-test.env`, port `5001`, and a second systemd service and Nginx site.

## 6. Firewall
```bash
ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw enable
```
Do **not** open port 1433. The app connects to SQL Server on `localhost`. From your PC, connect through an SSH tunnel instead:
`ssh -L 1433:localhost:1433 root@<ip>`, then in SSMS connect to `localhost`.

## Next
Continue with `README.md`: restore the database (`restore-db.sh`), fill in `/etc/mizara/mizara.env`, install the service and Nginx config, add HTTPS, and run `publish.ps1`.
