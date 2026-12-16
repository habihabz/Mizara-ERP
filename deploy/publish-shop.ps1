<#
  Upload the online shop (mizara-shop/) to the VPS.
    .\deploy\publish-shop.ps1 -Server root@200.97.161.59          # update
    .\deploy\publish-shop.ps1 -Server root@200.97.161.59 -Https   # first time: also gets the certificate
  Products, categories, prices and stock come from the ERP (Catalog menu) through /api/Store/,
  so catalogue changes need no publish — only code/design changes do.
#>
param(
    [Parameter(Mandatory)] [string]$Server,
    [switch]$Https
)
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$site = Join-Path $root 'mizara-shop'

# Stage a copy so the source keeps its ?v=__V__ tokens
$stage = Join-Path $env:TEMP 'mizara-shop-stage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item (Join-Path $site '*') $stage -Recurse
$version = Get-Date -Format 'yyyyMMddHHmm'
Get-ChildItem $stage -Filter *.html | ForEach-Object {
    $html = [IO.File]::ReadAllText($_.FullName)
    [IO.File]::WriteAllText($_.FullName, $html.Replace('__V__', $version), (New-Object Text.UTF8Encoding $false))
}

$tar = Join-Path $env:TEMP 'mizara-shop.tar.gz'
tar -czf $tar -C $stage .
if ($LASTEXITCODE) { throw 'tar failed' }
scp $tar (Join-Path $PSScriptRoot 'nginx-shop.conf') (Join-Path $PSScriptRoot 'nginx-shop-routes.conf') "${Server}:/tmp/"
if ($LASTEXITCODE) { throw 'scp failed' }

$certbot = if ($Https) { 'certbot --nginx -d shop.mizarafancy.com --non-interactive --agree-tos --register-unsafely-without-email --redirect' } else { 'true' }
# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @"
#
set -e
mkdir -p /var/www/mizara-shop.new
tar -xzf /tmp/mizara-shop.tar.gz -C /var/www/mizara-shop.new
rm -rf /var/www/mizara-shop && mv /var/www/mizara-shop.new /var/www/mizara-shop
chmod -R u=rwX,go=rX /var/www/mizara-shop   # archive from Windows carries 777 permissions

mkdir -p /etc/nginx/snippets
cp /tmp/nginx-shop-routes.conf /etc/nginx/snippets/mizara-shop.conf
CONF=/etc/nginx/sites-available/mizara-shop
if [ ! -f `$CONF ]; then
  cp /tmp/nginx-shop.conf `$CONF
  ln -sf `$CONF /etc/nginx/sites-enabled/mizara-shop
fi
nginx -t && systemctl reload nginx
$certbot
echo 'Shop published.'
"@
($remote -replace "`r", '') | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote publish failed' }
