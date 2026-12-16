#!/usr/bin/env bash
# Restore the Mizara ERP database from a .bak made on Windows, and create the app login.
# Usage (as root):
#   SA_PASSWORD='...' APP_DB_PASSWORD='...' bash restore-db.sh /var/mizara/backups/mizara-erp.bak
# APP_DB_PASSWORD must match the Password= in ConnectionStrings__ConnectionStr in /etc/mizara/mizara.env.
set -euo pipefail

BAK="${1:?Path to the .bak file}"
DB=mizara-erp
: "${SA_PASSWORD:?Set SA_PASSWORD}"
: "${APP_DB_PASSWORD:?Set APP_DB_PASSWORD}"
export SQLCMDPASSWORD="$SA_PASSWORD"

# SQL Server either installed natively or running in the Docker container "mssql"
# (Ubuntu versions without a Microsoft package, e.g. 26.04). The .bak path must be the same
# inside the container: /var/mizara/backups is mounted at the same path.
if docker ps --format '{{.Names}}' 2>/dev/null | grep -qx mssql; then
  SQL="docker exec -e SQLCMDPASSWORD mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b"
  chown 10001:0 "$BAK"
else
  SQL="/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b"
  chown mssql:mssql "$BAK"
fi

# Build one MOVE clause per file in the backup (logical names differ per machine)
MOVES=$($SQL -h -1 -W -s '|' -Q "SET NOCOUNT ON; RESTORE FILELISTONLY FROM DISK = N'$BAK'" \
  | awk -F'|' 'NF>3 && $1!="" {
      ext = ($3=="L") ? ".ldf" : ".mdf";
      if ($3=="D" && seen++) ext = "_" seen ".ndf";
      printf ", MOVE N'\''%s'\'' TO N'\''/var/opt/mssql/data/mizara-erp_%s%s'\''", $1, $1, ext }')
echo ">> Restoring $DB with:$MOVES"

$SQL -Q "RESTORE DATABASE [$DB] FROM DISK = N'$BAK' WITH REPLACE, RECOVERY $MOVES"

$SQL -d "$DB" -Q "
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'mizara_app')
    EXEC('CREATE LOGIN mizara_app WITH PASSWORD = ''$APP_DB_PASSWORD'', CHECK_POLICY = ON');
ELSE
    EXEC('ALTER LOGIN mizara_app WITH PASSWORD = ''$APP_DB_PASSWORD''');
IF EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'mizara_app')
    DROP USER mizara_app;
CREATE USER mizara_app FOR LOGIN mizara_app;
ALTER ROLE db_owner ADD MEMBER mizara_app;
SELECT dbo.GetGulfTime() AS gulf_time_check;"

echo ">> Restored. Check gulf_time_check above is the current UAE time."
