#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Script:RebuildRoot = Split-Path -Parent $PSScriptRoot
$Script:ConfigPath = Join-Path $Script:RebuildRoot "config\environment.json"
$Script:BackupRoot = "D:\Backup\Windows-Rebuild-State\backups"
$Script:EnvironmentBackupRoot = Join-Path $Script:BackupRoot "Environment"
$Script:LogRoot = "D:\Backup\Windows-Rebuild-State\logs"

# ------------------------------------------------------------
# Output helpers
# ------------------------------------------------------------

function Write-Step {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-OK {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-WarnMessage {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Fail {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Host "[FAIL] $Message" -ForegroundColor Red
}

# ------------------------------------------------------------
# Logging
# ------------------------------------------------------------

function Initialize-RebuildDirectories {

    Ensure-Directory -Path $Script:BackupRoot
    Ensure-Directory -Path $Script:EnvironmentBackupRoot
    Ensure-Directory -Path $Script:LogRoot
}

function Write-RebuildLog {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Initialize-RebuildDirectories

    $logPath = Join-Path $Script:LogRoot "rebuild.log"

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    Add-Content `
        -LiteralPath $logPath `
        -Value "[$timestamp] $Message"
}

# ------------------------------------------------------------
# Configuration
# ------------------------------------------------------------

function Get-EnvironmentConfig {

    if (-not (Test-Path -LiteralPath $Script:ConfigPath)) {
        throw "Configuration file not found: $Script:ConfigPath"
    }

    return Get-Content `
        -LiteralPath $Script:ConfigPath `
        -Raw |
        ConvertFrom-Json
}

# ------------------------------------------------------------
# Directory management
# ------------------------------------------------------------

function Ensure-Directory {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw "Directory path cannot be empty."
    }

    if (-not (Test-Path -LiteralPath $Path)) {

        New-Item `
            -ItemType Directory `
            -Path $Path `
            -Force |
            Out-Null

        Write-OK "Created directory: $Path"

        Write-RebuildLog "Created directory: $Path"
    }
}

# ------------------------------------------------------------
# PATH helpers
# ------------------------------------------------------------

function Normalize-PathEntry {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Path
    )

    if ($null -eq $Path) {
        return $null
    }

    $value = $Path.Trim()

    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    # Remove surrounding quotes that sometimes appear
    # in manually-created PATH entries.
    $value = $value.Trim('"').Trim()

    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    # Expand environment variables when possible.
    try {
        $value = [Environment]::ExpandEnvironmentVariables($value)
    }
    catch {
        # Keep original value if expansion fails.
    }

    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    # Convert to full path only when it looks like a filesystem path.
    try {
        if (
            $value -match '^[A-Za-z]:\\' -or
            $value.StartsWith('\\')
        ) {
            $value = [System.IO.Path]::GetFullPath($value)
        }
    }
    catch {
        # Preserve the original entry if normalization fails.
    }

    if ($value.Length -gt 3) {
        $value = $value.TrimEnd('\')
    }

    return $value
}

function Get-PathEntries {
    param(
        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    $target = [EnvironmentVariableTarget]::$Scope

    $path = [Environment]::GetEnvironmentVariable(
        "Path",
        $target
    )

    if ([string]::IsNullOrWhiteSpace($path)) {
        return @()
    }

    $result = New-Object System.Collections.Generic.List[string]

    foreach ($entry in ($path -split ';')) {

        # IMPORTANT:
        # Windows PATH strings commonly end with a semicolon.
        # That creates an empty string after -split.
        # Ignore empty entries before calling Normalize-PathEntry.
        if ([string]::IsNullOrWhiteSpace($entry)) {
            continue
        }

        $normalized = Normalize-PathEntry -Path $entry

        if ([string]::IsNullOrWhiteSpace($normalized)) {
            continue
        }

        $duplicate = $result |
            Where-Object {
                $_.TrimEnd('\') -ieq $normalized.TrimEnd('\')
            }

        if (-not $duplicate) {
            $result.Add($normalized)
        }
    }

    return @($result)
}

function Get-PersistentEnvironmentVariable {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    return [Environment]::GetEnvironmentVariable(
        $Name,
        [EnvironmentVariableTarget]::$Scope
    )
}

# ------------------------------------------------------------
# PATH backup
# ------------------------------------------------------------

function Backup-Path {
    param(
        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    Initialize-RebuildDirectories

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

    $backupFile = Join-Path `
        $Script:EnvironmentBackupRoot `
        "Path-$Scope-$timestamp.txt"

    $path = [Environment]::GetEnvironmentVariable(
        "Path",
        [EnvironmentVariableTarget]::$Scope
    )

    if ($null -eq $path) {
        $path = ""
    }

    Set-Content `
        -LiteralPath $backupFile `
        -Value $path `
        -Encoding UTF8

    Write-RebuildLog `
        "Backed up $Scope PATH to $backupFile"

    Write-OK `
        "$Scope PATH backup created: $backupFile"

    return $backupFile
}

# ------------------------------------------------------------
# Add PATH entry safely
# ------------------------------------------------------------

function Add-ToPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    $normalizedPath = Normalize-PathEntry -Path $Path

    if ([string]::IsNullOrWhiteSpace($normalizedPath)) {
        throw "PATH entry cannot be empty."
    }

    if (-not (Test-Path -LiteralPath $normalizedPath)) {

        Write-WarnMessage `
            "PATH entry does not exist yet: $normalizedPath"

        return
    }

    Write-Step "Updating $Scope PATH"

    $entries = @(Get-PathEntries -Scope $Scope)

    $existing = $entries |
        Where-Object {
            $_.TrimEnd('\') -ieq $normalizedPath.TrimEnd('\')
        }

    if ($existing) {

        Write-OK `
            "Already in $Scope PATH: $normalizedPath"

        Write-RebuildLog `
            "PATH unchanged; entry already exists: [$Scope] $normalizedPath"

        return
    }

    # Backup before modifying PATH.
    $backupFile = Backup-Path -Scope $Scope

    $newEntries = @(
        $entries
        $normalizedPath
    )

    $newPath = $newEntries -join ';'

    [Environment]::SetEnvironmentVariable(
        "Path",
        $newPath,
        [EnvironmentVariableTarget]::$Scope
    )

    # Verify persistent value immediately.
    $verifiedPath = [Environment]::GetEnvironmentVariable(
        "Path",
        [EnvironmentVariableTarget]::$Scope
    )

    if ([string]::IsNullOrWhiteSpace($verifiedPath)) {
        throw "PATH modification resulted in an empty persistent PATH."
    }

    $verifiedEntries = @(
        $verifiedPath -split ';' |
        Where-Object {
            -not [string]::IsNullOrWhiteSpace($_)
        }
    )

    $verified = $false

    foreach ($verifiedEntry in $verifiedEntries) {

        $normalizedVerifiedEntry =
            Normalize-PathEntry -Path $verifiedEntry

        if (
            -not [string]::IsNullOrWhiteSpace($normalizedVerifiedEntry) -and
            $normalizedVerifiedEntry.TrimEnd('\') -ieq
            $normalizedPath.TrimEnd('\')
        ) {
            $verified = $true
            break
        }
    }

    if (-not $verified) {

        throw `
            "PATH modification could not be verified for $Scope."
    }

    Write-OK `
        "Added to $Scope PATH: $normalizedPath"

    Write-RebuildLog `
        "Added PATH entry: [$Scope] $normalizedPath"

    Write-RebuildLog `
        "PATH backup: $backupFile"
}

# ------------------------------------------------------------
# Remove PATH entry safely
# ------------------------------------------------------------

function Remove-FromPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    $normalizedPath = Normalize-PathEntry -Path $Path

    if ([string]::IsNullOrWhiteSpace($normalizedPath)) {
        throw "PATH entry cannot be empty."
    }

    $entries = @(Get-PathEntries -Scope $Scope)

    $remaining = @(
        $entries |
        Where-Object {
            $_.TrimEnd('\') -ine $normalizedPath.TrimEnd('\')
        }
    )

    if ($remaining.Count -eq $entries.Count) {

        Write-OK `
            "PATH entry not present; nothing to remove: $normalizedPath"

        return
    }

    $backupFile = Backup-Path -Scope $Scope

    $newPath = $remaining -join ';'

    [Environment]::SetEnvironmentVariable(
        "Path",
        $newPath,
        [EnvironmentVariableTarget]::$Scope
    )

    Write-OK `
        "Removed from $Scope PATH: $normalizedPath"

    Write-RebuildLog `
        "Removed PATH entry: [$Scope] $normalizedPath"

    Write-RebuildLog `
        "PATH backup: $backupFile"
}

# ------------------------------------------------------------
# Environment variable management
# ------------------------------------------------------------

function Set-EnvironmentVariableSafe {
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Value,

        [ValidateSet("User", "Machine")]
        [string]$Scope = "User"
    )

    $target = [EnvironmentVariableTarget]::$Scope

    $current = [Environment]::GetEnvironmentVariable(
        $Name,
        $target
    )

    if ($current -ceq $Value) {

        Write-OK `
            "$Scope environment variable already correct: $Name=$Value"

        return
    }

    [Environment]::SetEnvironmentVariable(
        $Name,
        $Value,
        $target
    )

    $verified = [Environment]::GetEnvironmentVariable(
        $Name,
        $target
    )

    if ($verified -cne $Value) {
        throw `
            "Failed to verify environment variable: $Name"
    }

    Write-OK `
        "$Scope environment variable: $Name=$Value"

    Write-RebuildLog `
        "Set environment variable: [$Scope] $Name=$Value"
}

# ------------------------------------------------------------
# Command verification
# ------------------------------------------------------------

function Test-CommandExists {
    param(
        [Parameter(Mandatory)]
        [string]$Command
    )

    return $null -ne (
        Get-Command `
            $Command `
            -ErrorAction SilentlyContinue
    )
}

# ------------------------------------------------------------
# File verification
# ------------------------------------------------------------

function Test-FileExists {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    return Test-Path `
        -LiteralPath $Path `
        -PathType Leaf
}

# ------------------------------------------------------------
# Directory verification
# ------------------------------------------------------------

function Test-DirectoryExists {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    return Test-Path `
        -LiteralPath $Path `
        -PathType Container
}

# ------------------------------------------------------------
# Environment summary
# ------------------------------------------------------------

function Show-EnvironmentSummary {

    Write-Step "Environment summary"

    Write-Host "Rebuild root : $Script:RebuildRoot"
    Write-Host "Config       : $Script:ConfigPath"
    Write-Host "Backup root  : $Script:BackupRoot"
    Write-Host "Log root     : $Script:LogRoot"

    Write-Host ""
    Write-Host "Windows user:" -ForegroundColor Yellow
    Write-Host "  Username   : $env:USERNAME"
    Write-Host "  Profile    : $env:USERPROFILE"
    Write-Host "  Local App  : $env:LOCALAPPDATA"
    Write-Host "  Roaming App: $env:APPDATA"

    Write-Host ""
    Write-Host "User PATH entries:" -ForegroundColor Yellow

    foreach ($entry in @(Get-PathEntries -Scope User)) {
        Write-Host "  $entry"
    }

    Write-Host ""
    Write-Host "Machine PATH entries:" -ForegroundColor Yellow

    foreach ($entry in @(Get-PathEntries -Scope Machine)) {
        Write-Host "  $entry"
    }
}
