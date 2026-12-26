#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring Flutter SDK"

$config = Get-EnvironmentConfig

$flutterRoot = Join-Path ([string]$config.roots.sdk) "flutter"
$flutterBin = Join-Path $flutterRoot "bin"
$flutterBat = Join-Path $flutterBin "flutter.bat"
$dartBat = Join-Path $flutterBin "dart.bat"
$pubCache = Join-Path ([string]$config.roots.packages) "Flutter\PubCache"

Write-Host "Flutter SDK : $flutterRoot"
Write-Host "Flutter bin : $flutterBin"
Write-Host "Pub cache   : $pubCache"

# Validate the existing installation. Never download or extract the SDK here.
if (-not (Test-DirectoryExists -Path $flutterRoot)) {
    throw "Flutter SDK directory not found: $flutterRoot"
}
if (-not (Test-FileExists -Path $flutterBat)) {
    throw "Flutter command not found: $flutterBat"
}
if (-not (Test-FileExists -Path $dartBat)) {
    throw "Dart command not found: $dartBat"
}

Write-OK "Existing Flutter and Dart commands verified"

# Keep the package cache on D:. Existing cache contents are preserved.
Ensure-Directory -Path $pubCache

Set-EnvironmentVariableSafe `
    -Name "PUB_CACHE" `
    -Value $pubCache `
    -Scope User

# Make the variable available to this process as well as future terminals.
$env:PUB_CACHE = $pubCache

# Add Flutter to persistent User PATH through the shared safe helper.
Add-ToPath -Path $flutterBin -Scope User

# Update only this PowerShell process's PATH if the entry is not already present.
$processEntries = @(
    $env:Path -split ';' |
    Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)

$processHasFlutter = $false
foreach ($entry in $processEntries) {
    $normalizedEntry = Normalize-PathEntry -Path $entry
    $normalizedFlutterBin = Normalize-PathEntry -Path $flutterBin

    if (
        -not [string]::IsNullOrWhiteSpace($normalizedEntry) -and
        $normalizedEntry.TrimEnd('\') -ieq
        $normalizedFlutterBin.TrimEnd('\')
    ) {
        $processHasFlutter = $true
        break
    }
}

if (-not $processHasFlutter) {
    if ([string]::IsNullOrWhiteSpace($env:Path)) {
        $env:Path = $flutterBin
    }
    else {
        $env:Path = $env:Path.TrimEnd(';') + ';' + $flutterBin
    }
}

# Verify Flutter runs.
$flutterOutput = @(
    & $flutterBat --version 2>&1 |
    ForEach-Object { "$_" }
) -join "`n"
$flutterExitCode = $LASTEXITCODE

if ($flutterExitCode -ne 0) {
    throw "Flutter version check failed with exit code $flutterExitCode. $flutterOutput"
}
if ($flutterOutput -notmatch 'Flutter\s+\d+\.\d+\.\d+') {
    throw "Flutter returned an unexpected version response: $flutterOutput"
}

Write-OK "Flutter runs successfully"
Write-Host $flutterOutput

# Verify Dart runs.
$dartOutput = @(
    & $dartBat --version 2>&1 |
    ForEach-Object { "$_" }
) -join "`n"
$dartExitCode = $LASTEXITCODE

if ($dartExitCode -ne 0) {
    throw "Dart version check failed with exit code $dartExitCode. $dartOutput"
}
if ($dartOutput -notmatch 'Dart SDK version:\s*\d+\.\d+\.\d+') {
    throw "Dart returned an unexpected version response: $dartOutput"
}

Write-OK "Dart runs successfully"
Write-Host $dartOutput

# Verify persistent settings.
$persistentPubCache = Get-PersistentEnvironmentVariable -Name "PUB_CACHE" -Scope User
if ($persistentPubCache -ine $pubCache) {
    throw "Persistent PUB_CACHE mismatch. Expected '$pubCache'; found '$persistentPubCache'."
}

$pathEntries = @(Get-PathEntries -Scope User)
$pathContainsFlutter = $false
foreach ($entry in $pathEntries) {
    $normalizedEntry = Normalize-PathEntry -Path $entry
    $normalizedFlutterBin = Normalize-PathEntry -Path $flutterBin

    if (
        -not [string]::IsNullOrWhiteSpace($normalizedEntry) -and
        $normalizedEntry.TrimEnd('\') -ieq
        $normalizedFlutterBin.TrimEnd('\')
    ) {
        $pathContainsFlutter = $true
        break
    }
}

if (-not $pathContainsFlutter) {
    throw "Flutter bin directory is missing from persistent User PATH: $flutterBin"
}

Write-OK "Persistent Flutter PATH verified"
Write-OK "Persistent PUB_CACHE verified"
Write-Host ""
Write-Host "Flutter configuration completed." -ForegroundColor Green