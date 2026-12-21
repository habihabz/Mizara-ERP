<#
  Build the staff Android app (mizara-erp.mobile.app) and publish it at https://erp.mizarafancy.com/app/
  (nginx serves /var/www/mizara-app, see deploy/nginx-mizara-mobile.conf):
    /app/                         download page (deploy/app-download/index.html)
    /app/mizara-erp.apk           latest APK (the download link)
    /app/mizara-erp-<ver>+<build>.apk   same file, versioned (what the app downloads when it updates)
    /app/mizara-erp.json          { version, build, min_build, url, size_mb, date, notes }
  The app reads mizara-erp.json each time it opens after sign-in: a higher build asks to update; below
  min_build it must update. Default: the update is optional (min_build stays what the server already has, so
  apps below an earlier required build still must update); -Required makes this build a must-install.

  Bump `version:` in mizara-erp.mobile.app/pubspec.yaml first (e.g. 1.0.1+2 -> 1.0.2+3): the +build number decides.
  Updates only install over the old app when both are signed with the same key â€” always build on the same PC
  (release currently uses the debug key in %USERPROFILE%\.android\debug.keystore; keep a copy of it).

  .\deploy\publish-android.ps1 -Server root@203.0.113.10                      # build + upload (optional update)
  .\deploy\publish-android.ps1 -Server root@203.0.113.10 -Required            # everyone must install this build
  Release notes (-Notes) are stored in the version file only: the page and the app do not show them
  (staff see different screens by role).
  .\deploy\publish-android.ps1 -Server root@203.0.113.10 -SkipBuild            # upload the APK already built
#>
param(
    [string]$Server,
    [string]$Notes = '',
    [switch]$Required,
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Continue'   # flutter writes progress to stderr; native calls are checked with $LASTEXITCODE

$root = Split-Path $PSScriptRoot -Parent
$app  = Join-Path $root 'mizara-erp.mobile.app'
$out  = Join-Path $PSScriptRoot 'out\app'
if (-not $Server) { throw 'Pass -Server user@host.' }

$line = Select-String -Path (Join-Path $app 'pubspec.yaml') -Pattern '^version:\s*([0-9.]+)\+([0-9]+)' | Select-Object -First 1
if (-not $line) { throw 'version: x.y.z+build not found in pubspec.yaml' }
$version = $line.Matches[0].Groups[1].Value
$build   = [int]$line.Matches[0].Groups[2].Value

if (-not $SkipBuild) {
    Write-Host ">> Building the Android app $version+$build" -ForegroundColor Cyan
    Push-Location $app
    try {
        flutter build apk --release
        if ($LASTEXITCODE) { throw 'flutter build apk failed' }
    } finally { Pop-Location }
}
$apk = Join-Path $app 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path $apk)) { throw "APK not found: $apk" }

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null
$name = "mizara-erp-$version+$build.apk" -replace '\+', '-'
Copy-Item $apk (Join-Path $out $name)
Copy-Item $apk (Join-Path $out 'mizara-erp.apk')
Copy-Item (Join-Path $PSScriptRoot 'app-download\index.html') (Join-Path $out 'index.html')
$icon = Join-Path $app 'assets\images\app_icon.png'
if (Test-Path $icon) { Copy-Item $icon (Join-Path $out 'icon.png') }

# Optional update: keep the required minimum already published (0 if none yet).
$minBuild = $build
if (-not $Required) {
    $minBuild = 0
    $current = ssh $Server 'cat /var/www/mizara-app/mizara-erp.json 2>/dev/null'
    if ($LASTEXITCODE -eq 0 -and $current) {
        try { $minBuild = [int](($current -join "`n") | ConvertFrom-Json).min_build } catch { $minBuild = 0 }
    }
    if ($minBuild -gt $build) { $minBuild = $build }
}
Write-Host ">> Update for $version+${build}: $(if ($minBuild -ge $build) { 'required' } else { "optional (apps below build $minBuild must update)" })" -ForegroundColor Cyan

$info = [ordered]@{
    version   = $version
    build     = $build
    min_build = $minBuild
    url       = "/app/$name"
    size_mb   = [math]::Round((Get-Item $apk).Length / 1MB, 1)
    date      = (Get-Date -Format 'dd MMM yyyy')
    notes     = $Notes
}
# UTF-8 without BOM
[IO.File]::WriteAllText((Join-Path $out 'mizara-erp.json'), ($info | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))

$tar = Join-Path $PSScriptRoot 'out\mizara-app.tar.gz'
if (Test-Path $tar) { Remove-Item $tar -Force }
tar -czf $tar -C $out .
if ($LASTEXITCODE) { throw 'tar failed' }

Write-Host ">> Uploading to $Server" -ForegroundColor Cyan
scp $tar "${Server}:/tmp/mizara-app.tar.gz"
if ($LASTEXITCODE) { throw 'scp failed' }

# First line is a throw-away comment: Windows PowerShell prefixes piped text with a BOM.
$remote = @'
#
set -e
DIR=/var/www/mizara-app
sudo mkdir -p $DIR
sudo tar -xzf /tmp/mizara-app.tar.gz -C $DIR
sudo chown -R root:root $DIR
sudo chmod -R u=rwX,go=rX $DIR
# keep the last 3 versioned APKs
ls -1t $DIR/mizara-erp-*.apk 2>/dev/null | tail -n +4 | xargs -r sudo rm -f
rm -f /tmp/mizara-app.tar.gz
echo "published $(cat $DIR/mizara-erp.json | tr -d '\n ')"
'@
$remote = $remote -replace "`r", ''
$remote | ssh $Server 'bash -s'
if ($LASTEXITCODE) { throw 'Remote publish failed' }
Write-Host ">> Published ${version}+${build}: https://erp.mizarafancy.com/app/" -ForegroundColor Green
