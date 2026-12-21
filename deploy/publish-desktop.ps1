<#
  Publish the Windows desktop app installer (mizara-erp.desktop) on the app download page
  https://erp.mizarafancy.com/app/ (nginx serves /var/www/mizara-app, see deploy/nginx-mizara-mobile.conf):
    /app/mizara-erp-desktop-<ver>.exe   the installer (no spaces in the name; the last 2 are kept)
    /app/mizara-erp-desktop.json        { version, url, size_mb, date } — the page shows the Windows card from it
    /app/index.html                     download page (deploy/app-download/index.html)

  Build it first: bump "version" in mizara-erp.desktop/package.json, then `npm run dist` in mizara-erp.desktop.

  .\deploy\publish-desktop.ps1 -Server root@203.0.113.10
#>
param(
    [string]$Server
)
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$desk = Join-Path $root 'mizara-erp.desktop'
$out  = Join-Path $PSScriptRoot 'out\desktop'
if (-not $Server) { throw 'Pass -Server user@host.' }

$version = (Get-Content (Join-Path $desk 'package.json') -Raw | ConvertFrom-Json).version
$exe = Join-Path $desk "dist\Mizara ERP Setup $version.exe"
if (-not (Test-Path $exe)) { throw "Installer not found: $exe (run npm run dist in mizara-erp.desktop)" }

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null
$name = "mizara-erp-desktop-$version.exe"
Copy-Item $exe (Join-Path $out $name)
Copy-Item (Join-Path $PSScriptRoot 'app-download\index.html') (Join-Path $out 'index.html')

$info = [ordered]@{
    version = $version
    url     = "/app/$name"
    size_mb = [math]::Round((Get-Item $exe).Length / 1MB, 1)
    date    = (Get-Date -Format 'dd MMM yyyy')
}
[IO.File]::WriteAllText((Join-Path $out 'mizara-erp-desktop.json'), ($info | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))

$tar = Join-Path $PSScriptRoot 'out\mizara-desktop.tar'
if (Test-Path $tar) { Remove-Item $tar -Force }
tar -cf $tar -C $out .     # the installer is already compressed
if ($LASTEXITCODE) { throw 'tar failed' }

Write-Host ">> Uploading Mizara ERP $version for Windows to $Server" -ForegroundColor Cyan
scp $tar "${Server}:/tmp/mizara-desktop.tar"
if ($LASTEXITCODE) { throw 'scp failed' }

# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @'
#
set -e
DIR=/var/www/mizara-app
sudo mkdir -p $DIR
sudo tar -xf /tmp/mizara-desktop.tar -C $DIR
sudo chown -R root:root $DIR
sudo chmod -R u=rwX,go=rX $DIR
# keep the last 2 installers
ls -1t $DIR/mizara-erp-desktop-*.exe 2>/dev/null | tail -n +3 | xargs -r sudo rm -f
rm -f /tmp/mizara-desktop.tar
echo "published $(cat $DIR/mizara-erp-desktop.json | tr -d '\n ')"
'@
$remote = $remote -replace "`r", ''
$remote | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote publish failed' }
Write-Host ">> Published Windows $version : https://erp.mizarafancy.com/app/" -ForegroundColor Green
