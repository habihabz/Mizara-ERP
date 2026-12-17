<#
  Build the staff app (mizara-erp.mobile.app) for the browser and deploy it to the VPS at
  https://erp.mizarafancy.com/m/ (nginx serves /var/www/mizara-mobile; phones are sent there from the ERP pages,
  see deploy/nginx-mizara.conf). On an iPhone: open the address in Safari > Share > Add to Home Screen.
  Needs: Flutter SDK and OpenSSH (ssh/scp, built into Windows 10/11).

  .\deploy\publish-mobile-web.ps1 -Server root@203.0.113.10     # build + upload
  .\deploy\publish-mobile-web.ps1 -BuildOnly                     # just produce deploy\out\mizara-mobile-web.tar.gz
#>
param(
    [string]$Server,
    [switch]$BuildOnly
)
$ErrorActionPreference = 'Continue'   # flutter writes progress to stderr; native calls are checked with $LASTEXITCODE

$root = Split-Path $PSScriptRoot -Parent
$app  = Join-Path $root 'mizara-erp.mobile.app'
$out  = Join-Path $PSScriptRoot 'out'
$tar  = Join-Path $out 'mizara-mobile-web.tar.gz'

if (-not $BuildOnly -and -not $Server) { throw 'Pass -Server user@host, or -BuildOnly.' }
New-Item -ItemType Directory -Force $out | Out-Null

Write-Host '>> Building the staff app for the web (/m/)' -ForegroundColor Cyan
Push-Location $app
try {
    flutter pub get
    if ($LASTEXITCODE) { throw 'flutter pub get failed' }
    # --no-web-resources-cdn: serve the rendering engine from our server, not Google's CDN
    # --pwa-strategy=none: no offline cache, so every visit gets the latest version
    # --wasm: also builds a WebAssembly version (faster); browsers that cannot run it load the JavaScript one
    flutter build web --wasm --release --base-href /m/ --no-web-resources-cdn --pwa-strategy=none
    if ($LASTEXITCODE) { throw 'flutter build web failed' }
} finally { Pop-Location }

$web = Join-Path $app 'build\web'
if (-not (Test-Path (Join-Path $web 'index.html'))) { throw "index.html not found in $web" }
if (Test-Path $tar) { Remove-Item $tar -Force }
tar -czf $tar -C $web .
if ($LASTEXITCODE) { throw 'tar failed' }
Write-Host ">> Package: $tar" -ForegroundColor Green
if ($BuildOnly) { return }

Write-Host ">> Uploading to $Server" -ForegroundColor Cyan
scp $tar "${Server}:/tmp/mizara-mobile-web.tar.gz"
if ($LASTEXITCODE) { throw 'scp failed' }

# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @'
#
set -e
DIR=/var/www/mizara-mobile
sudo rm -rf $DIR.new && sudo mkdir -p $DIR.new
sudo tar -xzf /tmp/mizara-mobile-web.tar.gz -C $DIR.new
sudo chown -R root:root $DIR.new
sudo chmod -R u=rwX,go=rX $DIR.new        # archive from Windows carries 777 permissions
# pre-compressed copies for nginx gzip_static (about 10 MB -> 3 MB on the first visit)
sudo find $DIR.new -type f \( -name "*.js" -o -name "*.mjs" -o -name "*.wasm" -o -name "*.json" -o -name "*.html" -o -name "*.css" -o -name "*.otf" -o -name "*.ttf" -o -name "*.symbols" \) -size +1k -exec gzip -k -9 -f {} \;
sudo rm -rf $DIR.prev
if [ -d $DIR ]; then sudo mv $DIR $DIR.prev; fi
sudo mv $DIR.new $DIR
rm -f /tmp/mizara-mobile-web.tar.gz
echo "deployed $(cat $DIR/version.json)"
'@
$remote = $remote -replace "`r", ''
$remote | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote deploy failed' }
Write-Host '>> Deployed: https://erp.mizarafancy.com/m/' -ForegroundColor Green
