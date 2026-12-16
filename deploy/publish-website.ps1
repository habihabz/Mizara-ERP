<#
  Upload the public shop website (mizara-website/) to the VPS.
    .\deploy\publish-website.ps1 -Server root@200.97.161.59
  Content (shop details, slides, collections, products) is edited in the ERP: Website menu.
  The site reads it from /api/Public/ — Nginx forwards that path to the ERP API (deploy/nginx-website-api.conf).
  First run also installs the Nginx site; add -Https once mizarafancy.com and www point at the VPS.
#>
param(
    [Parameter(Mandatory)] [string]$Server,
    [switch]$Https,
    [switch]$ComingSoon   # publish only deploy\coming-soon (logo page) instead of the full site
)
$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$site = Join-Path $root 'mizara-website'

# Stage a copy so the source keeps its ?v=__V__ tokens
$stage = Join-Path $env:TEMP 'mizara-website-stage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null

if ($ComingSoon) {
    New-Item -ItemType Directory -Force (Join-Path $stage 'images') | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'coming-soon\index.html') $stage
    Copy-Item (Join-Path $site 'images\*') (Join-Path $stage 'images')
} else {
    Copy-Item (Join-Path $site '*') $stage -Recurse
    # Cache-busting: css/js are cached for 7 days, so every publish gets a new ?v=
    $version = Get-Date -Format 'yyyyMMddHHmm'
    Get-ChildItem $stage -Filter *.html | ForEach-Object {
        $html = [IO.File]::ReadAllText($_.FullName)
        [IO.File]::WriteAllText($_.FullName, $html.Replace('__V__', $version), (New-Object Text.UTF8Encoding $false))
    }
}

$tar = Join-Path $env:TEMP 'mizara-website.tar.gz'
tar -czf $tar -C $stage .
if ($LASTEXITCODE) { throw 'tar failed' }
scp $tar (Join-Path $PSScriptRoot 'nginx-website.conf') (Join-Path $PSScriptRoot 'nginx-website-api.conf') "${Server}:/tmp/"
if ($LASTEXITCODE) { throw 'scp failed' }

$certbot = if ($Https) { 'certbot --nginx -d mizarafancy.com -d www.mizarafancy.com --non-interactive --agree-tos --register-unsafely-without-email --redirect' } else { 'true' }
# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @"
#
set -e
mkdir -p /var/www/mizara-website.new
tar -xzf /tmp/mizara-website.tar.gz -C /var/www/mizara-website.new
rm -rf /var/www/mizara-website && mv /var/www/mizara-website.new /var/www/mizara-website
chmod -R u=rwX,go=rX /var/www/mizara-website   # archive from Windows carries 777 permissions

# /api/Public/ proxy + html no-cache, kept in a snippet so certbot's edits to the site file are never overwritten
mkdir -p /etc/nginx/snippets
cp /tmp/nginx-website-api.conf /etc/nginx/snippets/mizara-website-api.conf
CONF=/etc/nginx/sites-available/mizara-website
if [ ! -f `$CONF ]; then
  cp /tmp/nginx-website.conf `$CONF
  ln -sf `$CONF /etc/nginx/sites-enabled/mizara-website
elif ! grep -q 'mizara-website-api.conf' `$CONF; then
  cp `$CONF /var/mizara/backups/nginx-mizara-website.`$(date +%Y%m%d%H%M%S).bak 2>/dev/null || true
  sed -i 's|^\(\s*\)root /var/www/mizara-website;|&\n\1include snippets/mizara-website-api.conf;|' `$CONF
fi
nginx -t && systemctl reload nginx
$certbot
echo 'Website published.'
"@
($remote -replace "`r", '') | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote publish failed' }
