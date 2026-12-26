#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Windows-Rebuild pre-flight"

Write-Host "Current user      : $env:USERNAME"
Write-Host "User profile      : $env:USERPROFILE"
Write-Host "Local application : $env:LOCALAPPDATA"
Write-Host "Application data  : $env:APPDATA"
Write-Host "PowerShell        : $($PSVersionTable.PSVersion)"

# ------------------------------------------------------------
# Execution policy
# ------------------------------------------------------------

Write-Step "Checking PowerShell execution policy"

$policyList = Get-ExecutionPolicy -List
$policyList | Format-Table -AutoSize | Out-Host

$currentUserPolicy = Get-ExecutionPolicy -Scope CurrentUser

if ($currentUserPolicy -ne "RemoteSigned") {
    Write-WarnMessage "CurrentUser execution policy is '$currentUserPolicy'. Setting it to RemoteSigned."

    Set-ExecutionPolicy `
        -Scope CurrentUser `
        -ExecutionPolicy RemoteSigned `
        -Force

    $verifiedPolicy = Get-ExecutionPolicy -Scope CurrentUser

    if ($verifiedPolicy -ne "RemoteSigned") {
        throw "Unable to set CurrentUser execution policy to RemoteSigned."
    }

    Write-OK "CurrentUser execution policy corrected to RemoteSigned"
}
else {
    Write-OK "CurrentUser execution policy is already RemoteSigned"
}

# ------------------------------------------------------------
# D: availability
# ------------------------------------------------------------

Write-Step "Checking D: drive"

if (-not (Test-Path -LiteralPath "D:\" -PathType Container)) {
    throw "D: drive is not available. Windows-Rebuild requires D:."
}

Write-OK "D: drive is available"

# ------------------------------------------------------------
# Required rebuild files
# ------------------------------------------------------------

Write-Step "Checking rebuild structure"

$requiredFiles = @(
    "config\environment.json",
    "config\applications.json",
    "modules\Common.ps1",
    "modules\Environment.ps1",
    "modules\Applications.ps1"
)

foreach ($relativePath in $requiredFiles) {
    $path = Join-Path $RebuildRoot $relativePath

    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required rebuild file not found: $path"
    }
}

Write-OK "Required rebuild files are present"

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

Write-Step "Checking environment configuration"

$config = Get-EnvironmentConfig

if ($null -eq $config.roots) {
    throw "Environment configuration does not contain roots."
}

$requiredRoots = @(
    $config.roots.dev,
    $config.roots.projects,
    $config.roots.tools,
    $config.roots.sdk,
    $config.roots.data,
    $config.roots.packages,
    $config.roots.apps,
    $config.roots.portableApps,
    $config.roots.utilities,
    $config.roots.backup,
    $config.roots.downloads,
    $config.roots.temp,
    $config.roots.rebuild
)

foreach ($root in $requiredRoots) {
    if ([string]::IsNullOrWhiteSpace([string]$root)) {
        throw "Environment configuration contains an empty root."
    }

    Ensure-Directory ([string]$root)
}

Write-OK "Required configured directories are ready"

# ------------------------------------------------------------
# PATH safety
# ------------------------------------------------------------

Write-Step "Checking User PATH safety"

$userPath = [Environment]::GetEnvironmentVariable("Path", "User")

if ($null -eq $userPath) {
    $userPath = ""
}

$emptyCount = @(
    $userPath -split ';' |
    Where-Object { [string]::IsNullOrWhiteSpace($_) }
).Count

if ($emptyCount -gt 0) {
    Write-WarnMessage "User PATH contains $emptyCount empty entry/entries. Common.ps1 will ignore them safely."
}
else {
    Write-OK "User PATH contains no empty entries"
}

$pathEntries = @(Get-PathEntries -Scope User)

if ($pathEntries.Count -eq 0) {
    Write-WarnMessage "User PATH has no parsed entries."
}
else {
    Write-OK "User PATH parsed successfully: $($pathEntries.Count) entry/entries"
}

Write-OK "Pre-flight completed"
