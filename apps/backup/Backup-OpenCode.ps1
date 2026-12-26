[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# ============================================================
# OpenCode backup configuration
# ============================================================

$SourceConfig  = 'D:\Data\OpenCode\config'
$SourceData    = 'D:\Data\OpenCode\data'
$SourceDesktop = 'D:\Data\OpenCode\desktop\ai.opencode.desktop'

$BackupRoot = 'D:\Backup\Windows-Rebuild-State\backups\OpenCode'

# ============================================================
# Validate sources and application state
# ============================================================

$RequiredSources = @(
    $SourceConfig
    $SourceData
    $SourceDesktop
)

foreach ($Source in $RequiredSources) {
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Required source directory does not exist: $Source"
    }
}

# Avoid backing up active SQLite databases and Electron profile data.
$OpenCodeProcesses = @(
    Get-Process -ErrorAction SilentlyContinue |
        Where-Object {
            $_.ProcessName -match 'opencode'
        }
)

if ($OpenCodeProcesses.Count -gt 0) {
    $OpenCodeProcesses |
        Select-Object ProcessName, Id, Path |
        Format-Table -AutoSize

    throw 'Close OpenCode CLI sessions and OpenCode Desktop before running this backup.'
}

# Confirm the desktop profile is the intended D: directory.
$JunctionPath = Join-Path $env:APPDATA 'ai.opencode.desktop'

if (Test-Path -LiteralPath $JunctionPath) {
    $Junction = Get-Item -LiteralPath $JunctionPath -Force

    if ($Junction.LinkType -ne 'Junction' -or
        ($Junction.Target -join '') -ne $SourceDesktop) {
        throw "Desktop profile junction does not match the expected target: $JunctionPath"
    }
}
else {
    throw "Expected Desktop profile junction was not found: $JunctionPath"
}

# ============================================================
# Create a unique timestamped backup directory
# ============================================================

$Timestamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$BackupDir = Join-Path $BackupRoot $Timestamp

New-Item -ItemType Directory -Path $BackupDir -Force |
    Out-Null

# ============================================================
# Copy CLI configuration, CLI data, and Desktop profile
# ============================================================

$CopyJobs = @(
    @{
        Name        = 'CLI configuration'
        Source      = $SourceConfig
        Destination = Join-Path $BackupDir 'config'
    },
    @{
        Name        = 'CLI data'
        Source      = $SourceData
        Destination = Join-Path $BackupDir 'data'
    },
    @{
        Name        = 'Desktop profile'
        Source      = $SourceDesktop
        Destination = Join-Path $BackupDir 'desktop\ai.opencode.desktop'
    }
)

foreach ($Job in $CopyJobs) {
    Write-Host "`nBacking up $($Job.Name)..." -ForegroundColor Cyan
    Write-Host "Source:      $($Job.Source)"
    Write-Host "Destination: $($Job.Destination)"

    & robocopy `
        $Job.Source `
        $Job.Destination `
        /E `
        /COPY:DAT `
        /DCOPY:DAT `
        /R:2 `
        /W:2 `
        /XJ

    $CopyExitCode = $LASTEXITCODE

    # Robocopy exit codes 0-7 are non-fatal.
    # Exit codes 8 and above indicate a copy failure.
    if ($CopyExitCode -ge 8) {
        throw "Robocopy failed for $($Job.Name) with exit code $CopyExitCode. Backup directory: $BackupDir"
    }

    Write-Host "$($Job.Name) backup completed (Robocopy exit code: $CopyExitCode)." -ForegroundColor Green
}

# ============================================================
# Report backup location
# ============================================================

Write-Host "`nOpenCode backup completed successfully." -ForegroundColor Green
Write-Host "Backup directory: $BackupDir" -ForegroundColor Green

Write-Host "`nContents:" -ForegroundColor Cyan
Get-ChildItem -LiteralPath $BackupDir -Force |
    Select-Object Mode, Name, LastWriteTime |
    Format-Table -AutoSize

Write-Warning 'Protect this backup. OpenCode data may contain credentials, session information, and other sensitive data.'
