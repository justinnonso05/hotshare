param(
    [string]$Version = "1.2.1",
    [int]$Build = 13,
    [string]$MinSupported = "1.0.0",
    [string[]]$Notes = @(
        "Tap any completed transfer to open it directly, swipe right to delete, or swipe left to share",
        "Android 15+ Scoped Storage MediaStore fallback, SAF folder picker, and immediate cache cleanup",
        "User-friendly updater errors and clipboard text overflow fixes"
    ),
    [switch]$Beta,
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"

$Owner = "justinnonso05"
$Repo = "hotshare"
$Tag = "v$Version"
$ManifestName = if ($Beta) { "version-beta.json" } else { "version.json" }

if (-not $SkipBuild) {
    Write-Host "1/4 Building Android Release APK..." -ForegroundColor Cyan
    flutter build apk --release --dart-define=STORE=direct
    if ($LASTEXITCODE -ne 0) { throw "APK build failed" }

    Write-Host "2/4 Building Windows Release..." -ForegroundColor Cyan
    flutter build windows --release --dart-define=STORE=direct
    if ($LASTEXITCODE -ne 0) { throw "Windows build failed" }

    Write-Host "3/4 Compiling Windows Inno Setup Installer..." -ForegroundColor Cyan
    $IsccPath = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    if (-not (Test-Path $IsccPath)) {
        $IsccPath = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
    }
    & $IsccPath "windows\installer\hotshare_setup.iss"
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup compile failed" }
}

$ApkPath = "build\app\outputs\flutter-apk\app-release.apk"
$ExePath = "build\installer\HotShare-Setup-x64.exe"

if (-not (Test-Path $ApkPath)) { throw "Missing APK: $ApkPath" }
if (-not (Test-Path $ExePath)) { throw "Missing Installer: $ExePath" }

$ApkHash = (Get-FileHash $ApkPath -Algorithm SHA256).Hash.ToLower()
$ApkSize = (Get-Item $ApkPath).Length
$ExeHash = (Get-FileHash $ExePath -Algorithm SHA256).Hash.ToLower()
$ExeSize = (Get-Item $ExePath).Length

$ReleaseDir = "build\release"
New-Item -ItemType Directory -Force -Path $ReleaseDir | Out-Null

$ManifestObj = @{
    version      = $Version
    build        = $Build
    minSupported = $MinSupported
    releasedAt   = (Get-Date -Format "yyyy-MM-dd")
    notes        = $Notes
    android      = @{
        url    = "https://github.com/$Owner/$Repo/releases/download/$Tag/app-release.apk"
        sha256 = $ApkHash
        size   = $ApkSize
    }
    windows      = @{
        url    = "https://github.com/$Owner/$Repo/releases/download/$Tag/HotShare-Setup-x64.exe"
        sha256 = $ExeHash
        size   = $ExeSize
    }
}

$ManifestPath = Join-Path $ReleaseDir $ManifestName
$ManifestObj | ConvertTo-Json -Depth 5 | Set-Content -Path $ManifestPath -Encoding UTF8

Write-Host "4/4 Signing $ManifestPath..." -ForegroundColor Cyan
dart run scripts/sign_manifest.dart $ManifestPath
if ($LASTEXITCODE -ne 0) { throw "Manifest signing failed" }

Copy-Item $ApkPath (Join-Path $ReleaseDir "app-release.apk") -Force
Copy-Item $ExePath (Join-Path $ReleaseDir "HotShare-Setup-x64.exe") -Force

Write-Host ""
Write-Host "Release bundle ready in $ReleaseDir\:" -ForegroundColor Green
Get-ChildItem $ReleaseDir | Select-Object Name, Length
Write-Host ""
Write-Host "Upload these 4 files to GitHub Release $Tag!" -ForegroundColor Yellow
