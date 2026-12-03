<#
.SYNOPSIS
    Builds Axis in release mode and packages it into dist\Axis-{OSName}-{Version}.zip.
#>
[CmdletBinding()]
param(
    [switch]$SkipAnalyze,
    [switch]$IncludeBuildNumber
)

$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $ProjectRoot

# Ensure Flutter & Pub cache are available even in a fresh shell.
if (-not $env:PUB_CACHE -and (Test-Path 'E:\Dev\pub-cache')) {
    $env:PUB_CACHE = 'E:\Dev\pub-cache'
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue) -and (Test-Path 'E:\Dev\flutter\bin')) {
    $env:Path = "E:\Dev\flutter\bin;$env:Path"
}

$pubspecPath = Join-Path $ProjectRoot 'pubspec.yaml'
if (-not (Test-Path $pubspecPath)) {
    throw "pubspec.yaml not found at $pubspecPath"
}

$versionLine = Select-String -Path $pubspecPath -Pattern '^\s*version:\s*([^\s#]+)' | Select-Object -First 1
if (-not $versionLine) {
    throw "Could not parse 'version:' from pubspec.yaml"
}

$rawVersion = $versionLine.Matches[0].Groups[1].Value.Trim()
$version = if ($IncludeBuildNumber) { $rawVersion } else { ($rawVersion -split '\+')[0] }

$osName = if ($IsLinux) {
    'Linux'
} elseif ($IsMacOS) {
    'macOS'
} else {
    'Windows'
}

$buildTarget = switch ($osName) {
    'Windows' { 'windows' }
    'Linux'   { 'linux' }
    'macOS'   { 'macos' }
}

Write-Host "==> Axis $version ($osName)" -ForegroundColor Cyan

if (-not $SkipAnalyze) {
    Write-Host "==> Running flutter analyze..." -ForegroundColor Yellow
    & flutter analyze
    if ($LASTEXITCODE -ne 0) {
        throw "flutter analyze failed with exit code $LASTEXITCODE"
    }
}

Write-Host "==> Building release ($buildTarget)..." -ForegroundColor Yellow
& flutter build $buildTarget --release
if ($LASTEXITCODE -ne 0) {
    throw "flutter build $buildTarget --release failed with exit code $LASTEXITCODE"
}

$releaseDir = switch ($osName) {
    'Windows' { Join-Path $ProjectRoot 'build\windows\x64\runner\Release' }
    'Linux'   { Join-Path $ProjectRoot 'build\linux\x64\release\bundle' }
    'macOS'   { Join-Path $ProjectRoot 'build\macos\Build\Products\Release' }
}

if (-not (Test-Path $releaseDir)) {
    throw "Release output directory not found: $releaseDir"
}

$distDir = Join-Path $ProjectRoot 'dist'
if (-not (Test-Path $distDir)) {
    New-Item -ItemType Directory -Path $distDir | Out-Null
}

$zipName = "Axis-$osName-$version.zip"
$zipPath = Join-Path $distDir $zipName
if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}

Write-Host "==> Packing $zipName..." -ForegroundColor Yellow
Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force

$sizeMb = [math]::Round((Get-Item $zipPath).Length / 1MB, 2)
Write-Host "==> Done: $zipPath ($sizeMb MB)" -ForegroundColor Green
