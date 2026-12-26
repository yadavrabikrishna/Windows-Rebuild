#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring portable VS Code"

$config = Get-EnvironmentConfig

$vscodeRoot = $config.applications.vscode
$vscodeBin = Join-Path $vscodeRoot "bin"
$vscodeExe = Join-Path $vscodeRoot "Code.exe"
$vscodeData = Join-Path $vscodeRoot "data"

Write-Host "VS Code root: $vscodeRoot"
Write-Host "VS Code executable: $vscodeExe"
Write-Host "VS Code CLI directory: $vscodeBin"
Write-Host "VS Code portable data: $vscodeData"

# ------------------------------------------------------------
# Verify VS Code installation
# ------------------------------------------------------------

Write-Step "Verifying VS Code installation"

if (-not (Test-DirectoryExists -Path $vscodeRoot)) {
    throw "Portable VS Code directory not found: $vscodeRoot"
}

if (-not (Test-FileExists -Path $vscodeExe)) {
    throw "VS Code executable not found: $vscodeExe"
}

if (-not (Test-DirectoryExists -Path $vscodeBin)) {
    throw "VS Code CLI directory not found: $vscodeBin"
}

$codeCmd = Join-Path $vscodeBin "code.cmd"

if (-not (Test-FileExists -Path $codeCmd)) {
    throw "VS Code CLI not found: $codeCmd"
}

Write-OK "VS Code executable verified"
Write-OK "VS Code CLI verified"

# ------------------------------------------------------------
# Verify Portable Mode
# ------------------------------------------------------------

Write-Step "Verifying VS Code Portable Mode"

if (-not (Test-DirectoryExists -Path $vscodeData)) {
    throw "VS Code Portable Mode data directory not found: $vscodeData"
}

$portableDataDirectories = @(
    (Join-Path $vscodeData "user-data"),
    (Join-Path $vscodeData "extensions"),
    (Join-Path $vscodeData "shared-data")
)

foreach ($directory in $portableDataDirectories) {

    if (-not (Test-DirectoryExists -Path $directory)) {
        throw "Expected VS Code portable directory not found: $directory"
    }
}

Write-OK "VS Code Portable Mode verified"
Write-OK "Portable user-data directory verified"
Write-OK "Portable extensions directory verified"
Write-OK "Portable shared-data directory verified"

# ------------------------------------------------------------
# Check VS Code version
# ------------------------------------------------------------

Write-Step "Checking VS Code version"

$versionOutput = & $codeCmd --version 2>&1

if ($LASTEXITCODE -ne 0) {
    throw "VS Code CLI version check failed. Exit code: $LASTEXITCODE"
}

$versionLines = @(
    $versionOutput |
    Where-Object {
        -not [string]::IsNullOrWhiteSpace($_)
    }
)

if ($versionLines.Count -eq 0) {
    throw "VS Code CLI version check returned no output."
}

$vscodeVersion = $versionLines[0].ToString().Trim()

Write-OK "VS Code version: $vscodeVersion"

# ------------------------------------------------------------
# Add VS Code CLI to User PATH
# ------------------------------------------------------------

Write-Step "Adding VS Code CLI to User PATH"

Add-ToPath `
    -Path $vscodeBin `
    -Scope User

# ------------------------------------------------------------
# Set VS Code environment variables
# ------------------------------------------------------------

Write-Step "Setting VS Code environment variables"

Set-EnvironmentVariableSafe `
    -Name "VSCODE_ROOT" `
    -Value $vscodeRoot `
    -Scope User

Set-EnvironmentVariableSafe `
    -Name "VSCODE_BIN" `
    -Value $vscodeBin `
    -Scope User

Set-EnvironmentVariableSafe `
    -Name "VSCODE_DATA" `
    -Value $vscodeData `
    -Scope User

# ------------------------------------------------------------
# Installation verification
# ------------------------------------------------------------

Write-Step "VS Code installation verification"

if (-not (Test-FileExists -Path $vscodeExe)) {
    throw "VS Code executable disappeared during configuration."
}

if (-not (Test-FileExists -Path $codeCmd)) {
    throw "VS Code CLI disappeared during configuration."
}

if (-not (Test-DirectoryExists -Path $vscodeData)) {
    throw "VS Code portable data directory disappeared during configuration."
}

Write-OK "Portable VS Code executable verified"
Write-OK "VS Code CLI PATH configured"
Write-OK "VS Code Portable Mode verified"

Write-Host ""
Write-Host "Portable VS Code configuration completed." -ForegroundColor Green
Write-Host "Version : $vscodeVersion" -ForegroundColor Green
Write-Host "Location: $vscodeRoot" -ForegroundColor Green
