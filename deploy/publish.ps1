<#
  Build Mizara ERP (Angular + .NET 8) on this PC and deploy it to the Ubuntu VPS.
  Needs: Node/npm, .NET 8 SDK, and OpenSSH (ssh/scp, built into Windows 10/11).

  .\deploy\publish.ps1 -Server root@203.0.113.10        # build + upload + restart
  .\deploy\publish.ps1 -BuildOnly                        # just produce deploy\out\mizara-erp.tar.gz
#>
param(
    [string]$Server,
    [switch]$BuildOnly
)
# 'Continue': npm/ng/dotnet write progress to stderr, which Windows PowerShell 5.1 would turn into
# terminating errors under 'Stop'. Every native call is checked with $LASTEXITCODE instead.
$ErrorActionPreference = 'Continue'

$root   = Split-Path $PSScriptRoot -Parent
$client = Join-Path $root 'mizara-erp.client'
$serverProject = Join-Path $root 'Mizara-Erp.Server\Mizara-Erp.Server.csproj'
$out    = Join-Path $PSScriptRoot 'out'
$app    = Join-Path $out 'app'
$tar    = Join-Path $out 'mizara-erp.tar.gz'

if (-not $BuildOnly -and -not $Server) { throw 'Pass -Server user@host, or -BuildOnly.' }

$prodEnv = Get-Content (Join-Path $client 'src\environments\environment.prod.ts') -Raw
if ($prodEnv -match 'YOUR-') {
    throw 'Set serverHostAddress in mizara-erp.client\src\environments\environment.prod.ts to https://<your domain> first.'
}

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $app | Out-Null

Write-Host '>> Building Angular (production)' -ForegroundColor Cyan
Push-Location $client
try {
    if (-not (Test-Path 'node_modules')) { npm ci; if ($LASTEXITCODE) { throw 'npm ci failed' } }
    npx ng build --configuration production
    if ($LASTEXITCODE) { throw 'ng build failed' }
} finally { Pop-Location }

Write-Host '>> Publishing .NET API (framework-dependent, linux-x64)' -ForegroundColor Cyan
dotnet publish $serverProject -c Release -r linux-x64 --self-contained false -o $app
if ($LASTEXITCODE) { throw 'dotnet publish failed' }

# Put the SPA into wwwroot (served by UseStaticFiles + MapFallbackToFile("index.html"))
$dist = Join-Path $client 'dist\mizara-erp.client'
if (Test-Path (Join-Path $dist 'browser\index.html')) { $dist = Join-Path $dist 'browser' }
if (-not (Test-Path (Join-Path $dist 'index.html'))) { throw "index.html not found in $dist" }
$wwwroot = Join-Path $app 'wwwroot'
foreach ($leftover in 'tempfiles', 'uploads') {
    $p = Join-Path $wwwroot $leftover
    if (Test-Path $p) { Remove-Item $p -Recurse -Force }
}
New-Item -ItemType Directory -Force $wwwroot | Out-Null
Copy-Item (Join-Path $dist '*') $wwwroot -Recurse -Force -ErrorAction Stop
Remove-Item (Join-Path $app 'appsettings.Development.json') -ErrorAction SilentlyContinue

tar -czf $tar -C $app .
if ($LASTEXITCODE) { throw 'tar failed' }
Write-Host ">> Package: $tar" -ForegroundColor Green
if ($BuildOnly) { return }

Write-Host ">> Uploading to $Server" -ForegroundColor Cyan
# A few retries for brief network hiccups. (Note: PowerShell variable names are case-insensitive, so never
# name another variable $server here: it would overwrite the -Server parameter.)
for ($try = 1; $try -le 5; $try++) {
    $scpOut = (scp $tar "${Server}:/tmp/mizara-erp.tar.gz" 2>&1 | ForEach-Object { "$_" }) -join ' '
    if ($LASTEXITCODE -eq 0) { break }
    Write-Host "Upload attempt $try failed: $scpOut" -ForegroundColor Yellow
    if ($try -eq 5) { throw "scp failed: $scpOut" }
    Start-Sleep -Seconds 15
}

# Attachments live in /var/mizara/attachments, so replacing the app folder loses nothing.
# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @'
#
set -e
APP=/var/www/mizara-erp
sudo systemctl stop mizara-erp || true
sudo rm -rf $APP.prev && sudo mv $APP $APP.prev && sudo mkdir -p $APP
sudo tar -xzf /tmp/mizara-erp.tar.gz -C $APP
sudo chown -R mizara:mizara $APP
sudo chmod -R u=rwX,go=rX $APP          # archive from Windows carries 777 permissions
sudo systemctl start mizara-erp
sleep 4
sudo systemctl --no-pager --lines=8 status mizara-erp || true
sudo systemctl is-active --quiet mizara-erp   # exit code of the deploy = is the app running
'@
$remote = $remote -replace "`r", ''
$remote | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote deploy failed. Previous release kept in /var/www/mizara-erp.prev' }
Write-Host '>> Deployed.' -ForegroundColor Green
