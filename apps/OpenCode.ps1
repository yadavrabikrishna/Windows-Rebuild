[CmdletBinding()]
param(
    [ValidateSet('Configure', 'Validate', 'RestoreDesktop')]
    [string]$Action = 'Validate',

    [string]$BackupPath,

    [switch]$ConfirmRestore
)

$ErrorActionPreference = 'Stop'

# ============================================================
# OpenCode paths
# ============================================================

$InstallDir = 'D:\Apps\Portable\OpenCode'
$BinDir = Join-Path $InstallDir 'bin'
$ExePath = Join-Path $BinDir 'opencode.exe'
$LauncherPath = Join-Path $InstallDir 'opencode.cmd'

$ConfigRoot = 'D:\Data\OpenCode\config'
$DataRoot = 'D:\Data\OpenCode\data'
$CacheRoot = 'D:\Data\OpenCode\cache'
$StateRoot = 'D:\Data\OpenCode\state'
$DesktopRoot = 'D:\Data\OpenCode\desktop'

$DesktopDestination = Join-Path $DesktopRoot 'ai.opencode.desktop'
$DesktopLink = Join-Path $env:APPDATA 'ai.opencode.desktop'

$TempRoot = 'D:\Temp\OpenCode'
$BackupRoot = 'D:\Backup\Windows-Rebuild-State\backups\OpenCode'

$Directories = @(
    $BinDir
    $ConfigRoot
    $DataRoot
    $CacheRoot
    $StateRoot
    $DesktopRoot
    $TempRoot
    $BackupRoot
)

# ============================================================
# Helper functions
# ============================================================

function Assert-OpenCodeClosed {
    $Processes = @(
        Get-Process -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ProcessName -match 'opencode'
            }
    )

    if ($Processes.Count -gt 0) {
        $Processes |
            Select-Object ProcessName, Id, Path |
            Format-Table -AutoSize

        throw 'Close OpenCode Desktop and all OpenCode CLI sessions before continuing.'
    }
}

function Assert-DesktopLinkIsSafe {
    # Inspect the profile path without following its target.
    $Item = Get-Item -LiteralPath $DesktopLink -Force `
        -ErrorAction SilentlyContinue

    if ($null -eq $Item) {
        return
    }

    if ($Item.LinkType -eq 'Junction') {
        $Target = (@($Item.Target) -join '').TrimEnd('\')
        $ExpectedTarget = $DesktopDestination.TrimEnd('\')

        if ($Target -ine $ExpectedTarget) {
            throw "Unexpected Desktop junction target: $Target. Expected: $ExpectedTarget. No changes made."
        }

        return
    }

    if ($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw "The Desktop profile path is a reparse point, but not the expected junction: $DesktopLink"
    }

    if ($Item.PSIsContainer) {
        return
    }

    throw "The Desktop profile path exists but is not a directory: $DesktopLink"
}

function Ensure-DesktopJunction {
    # Destination must exist before the junction is created.
    if (-not (Test-Path -LiteralPath $DesktopDestination -PathType Container)) {
        throw "Desktop data directory is missing: $DesktopDestination"
    }

    $Item = Get-Item -LiteralPath $DesktopLink -Force `
        -ErrorAction SilentlyContinue

    if ($null -ne $Item) {
        if ($Item.LinkType -eq 'Junction') {
            $Target = (@($Item.Target) -join '').TrimEnd('\')
            $ExpectedTarget = $DesktopDestination.TrimEnd('\')

            if ($Target -ieq $ExpectedTarget) {
                Write-Host 'Desktop junction already points to D:.' -ForegroundColor Green
                return
            }

            throw "Existing Desktop junction points elsewhere: $Target"
        }

        if ($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "Unexpected reparse point at $DesktopLink"
        }

        if ($Item.PSIsContainer) {
            throw "A normal Desktop profile directory already exists at $DesktopLink. It will not be overwritten. Inspect or migrate it manually."
        }

        throw "Unexpected file at Desktop profile path: $DesktopLink"
    }

    New-Item -ItemType Junction `
        -Path $DesktopLink `
        -Target $DesktopDestination |
        Out-Null

    Write-Host "Desktop junction created: $DesktopLink" -ForegroundColor Green
}

function Assert-PortableFiles {
    foreach ($File in @($ExePath, $LauncherPath)) {
        if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
            throw "Required OpenCode file is missing: $File"
        }
    }
}

# ============================================================
# Configure
# ============================================================

if ($Action -eq 'Configure') {
    Assert-PortableFiles

    foreach ($Directory in $Directories) {
        New-Item -ItemType Directory -Path $Directory -Force |
            Out-Null
    }

    Assert-DesktopLinkIsSafe

    $DesktopItem = Get-Item -LiteralPath $DesktopLink -Force `
        -ErrorAction SilentlyContinue

    if ($null -ne $DesktopItem -and
        $DesktopItem.LinkType -ne 'Junction' -and
        $DesktopItem.PSIsContainer) {

        if (Test-Path -LiteralPath $DesktopDestination) {
            throw @"
Both the original Desktop profile and the D: destination exist.

Original: $DesktopLink
D: target: $DesktopDestination

No files were moved or overwritten. Inspect both directories and resolve
their contents manually before running Configure again.
"@
        }

        Write-Host 'Moving the existing Desktop profile to D:...' -ForegroundColor Cyan

        Move-Item -LiteralPath $DesktopLink `
            -Destination $DesktopDestination
    }

    if (-not (Test-Path -LiteralPath $DesktopDestination -PathType Container)) {
        New-Item -ItemType Directory -Path $DesktopDestination |
            Out-Null
    }

    Ensure-DesktopJunction

    $UserPath = [Environment]::GetEnvironmentVariable('Path', 'User')

    $PathEntries = @(
        $UserPath -split ';' |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            }
    )

    $InstallPathPresent = @(
        $PathEntries |
            Where-Object {
                $_.Trim().TrimEnd('\') -ieq $InstallDir.TrimEnd('\')
            }
    ).Count -gt 0

    if (-not $InstallPathPresent) {
        $NewPathEntries = @($PathEntries) + $InstallDir
        $NewUserPath = $NewPathEntries -join ';'

        [Environment]::SetEnvironmentVariable(
            'Path',
            $NewUserPath,
            'User'
        )

        Write-Host 'Added OpenCode to the user PATH.' -ForegroundColor Green
    }
    else {
        Write-Host 'OpenCode is already in the user PATH.' -ForegroundColor Green
    }

    Write-Host ''
    Write-Host 'OpenCode recovery configuration completed.' -ForegroundColor Green
    Write-Host 'Close and reopen PowerShell to refresh PATH.'
}

# ============================================================
# Validate
# ============================================================

if ($Action -eq 'Validate') {
    Assert-PortableFiles

    foreach ($Directory in $Directories) {
        if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
            throw "Required directory is missing: $Directory"
        }
    }

    if (-not (Test-Path -LiteralPath $DesktopDestination -PathType Container)) {
        throw "Desktop profile data is missing: $DesktopDestination"
    }

    $DesktopItem = Get-Item -LiteralPath $DesktopLink -Force `
        -ErrorAction SilentlyContinue

    if ($null -eq $DesktopItem -or $DesktopItem.LinkType -ne 'Junction') {
        throw "Desktop profile junction is missing or incorrect: $DesktopLink. Run Configure after resolving any existing profile directory."
    }

    $Target = (@($DesktopItem.Target) -join '').TrimEnd('\')
    $ExpectedTarget = $DesktopDestination.TrimEnd('\')

    if ($Target -ine $ExpectedTarget) {
        throw "Desktop junction target mismatch. Found: $Target; expected: $ExpectedTarget"
    }

    Write-Host "`n=== OpenCode version ===" -ForegroundColor Cyan

    & $ExePath --version

    if ($LASTEXITCODE -ne 0) {
        throw 'OpenCode executable verification failed.'
    }

    Write-Host "`n=== OpenCode effective paths ===" -ForegroundColor Cyan

    $PathOutput = (& $LauncherPath debug paths 2>&1 | Out-String)
    $PathExitCode = $LASTEXITCODE

    Write-Output $PathOutput

    if ($PathExitCode -ne 0) {
        throw 'OpenCode path verification failed.'
    }

    foreach ($ExpectedPath in @(
        (Join-Path $ConfigRoot 'opencode'),
        (Join-Path $DataRoot 'opencode'),
        (Join-Path $CacheRoot 'opencode'),
        (Join-Path $StateRoot 'opencode')
    )) {
        if (-not $PathOutput.Contains($ExpectedPath)) {
            throw "Expected D: path was not found in OpenCode debug output: $ExpectedPath"
        }
    }

    Write-Host "`nDesktop junction verified." -ForegroundColor Green
    Write-Host 'OpenCode validation completed successfully.' -ForegroundColor Green
}

# ============================================================
# Restore Desktop profile from an existing backup
# ============================================================

if ($Action -eq 'RestoreDesktop') {
    if (-not $ConfirmRestore) {
        throw 'Restoration requires -ConfirmRestore. Review the backup path before confirming.'
    }

    if ([string]::IsNullOrWhiteSpace($BackupPath)) {
        throw 'Specify -BackupPath with the full path to a timestamped OpenCode backup directory.'
    }

    $ResolvedBackup = (Resolve-Path -LiteralPath $BackupPath).Path

    $RestoreSource = Join-Path $ResolvedBackup 'desktop\ai.opencode.desktop'

    if (-not (Test-Path -LiteralPath $RestoreSource -PathType Container)) {
        throw "Desktop profile backup was not found: $RestoreSource"
    }

    Assert-OpenCodeClosed
    Assert-DesktopLinkIsSafe

    $CurrentItem = Get-Item -LiteralPath $DesktopLink -Force `
        -ErrorAction SilentlyContinue

    if ($null -ne $CurrentItem -and
        $CurrentItem.LinkType -ne 'Junction') {
        throw "A normal profile directory already exists at $DesktopLink. Restore stopped to protect existing data."
    }

    if ($null -ne $CurrentItem -and
        $CurrentItem.LinkType -eq 'Junction' -and
        (Test-Path -LiteralPath $DesktopDestination -PathType Container)) {
        throw "The D: Desktop profile already exists. Restore will not overwrite it: $DesktopDestination"
    }

    if (Test-Path -LiteralPath $DesktopDestination) {
        throw "The D: Desktop destination already exists. Restore will not overwrite it: $DesktopDestination"
    }

    New-Item -ItemType Directory -Path $DesktopRoot -Force |
        Out-Null

    Write-Host "`nRestoring Desktop profile..." -ForegroundColor Cyan
    Write-Host "Source:      $RestoreSource"
    Write-Host "Destination: $DesktopDestination"

    & robocopy `
        $RestoreSource `
        $DesktopDestination `
        /E `
        /COPY:DAT `
        /DCOPY:DAT `
        /R:2 `
        /W:2 `
        /XJ

    $CopyExitCode = $LASTEXITCODE

    if ($CopyExitCode -ge 8) {
        throw "Desktop profile restore failed with Robocopy exit code $CopyExitCode. Inspect the destination before retrying."
    }

    Ensure-DesktopJunction

    Write-Host 'Desktop profile restored successfully.' -ForegroundColor Green
    Write-Host 'Run OpenCode.ps1 -Action Validate to verify the recovered setup.'
}
