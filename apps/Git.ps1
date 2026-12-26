#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring portable Git"

$config = Get-EnvironmentConfig

$gitRoot = $config.applications.git
$gitCmd = Join-Path $gitRoot "cmd"
$gitExe = Join-Path $gitCmd "git.exe"
$gitBash = Join-Path $gitRoot "git-bash.exe"

Write-Host "Git root: $gitRoot"
Write-Host "Git executable: $gitExe"

if (-not (Test-Path -LiteralPath $gitExe)) {
    throw "Portable Git executable not found: $gitExe"
}

if (-not (Test-Path -LiteralPath $gitBash)) {
    throw "Git Bash executable not found: $gitBash"
}

Write-Step "Checking Git version"

$gitVersion = & $gitExe --version

if ([string]::IsNullOrWhiteSpace($gitVersion)) {
    throw "Git version check returned no output."
}

Write-OK $gitVersion

Write-Step "Adding Git to User PATH"

Add-ToPath `
    -Path $gitCmd `
    -Scope User

Write-Step "Setting Git environment variables"

Set-EnvironmentVariableSafe `
    -Name "GIT_ROOT" `
    -Value $gitRoot `
    -Scope User

Set-EnvironmentVariableSafe `
    -Name "GIT_CMD" `
    -Value $gitCmd `
    -Scope User

Write-Step "Git installation verification"

if (-not (Test-Path -LiteralPath $gitExe)) {
    throw "Git executable disappeared during configuration."
}

if (-not (Test-Path -LiteralPath $gitBash)) {
    throw "Git Bash executable disappeared during configuration."
}

Write-OK "Portable Git executable verified"
Write-OK "Git Bash executable verified"
Write-OK "Git PATH configured"

Write-Host ""
Write-Host "Portable Git configuration completed." -ForegroundColor Green
Write-Host "Version: $gitVersion" -ForegroundColor Green
Write-Host "Location: $gitRoot" -ForegroundColor Green
