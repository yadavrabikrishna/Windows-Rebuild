#Requires -Version 5.1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$source = Join-Path $env:USERPROFILE ".expo"
$target = "D:\Data\Expo"

function Get-NormalizedPath {
    param([Parameter(Mandatory)][string]$Path)
    return [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
}

Write-Host "Expo global data configuration" -ForegroundColor Cyan
Write-Host "User path : $source"
Write-Host "D: target : $target"

if (-not (Test-Path -LiteralPath (Split-Path -Parent $target) -PathType Container)) {
    throw "Parent directory for Expo target is missing: $(Split-Path -Parent $target)"
}

if (Test-Path -LiteralPath $source) {
    $sourceItem = Get-Item -LiteralPath $source -Force

    if ($sourceItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        if ($sourceItem.LinkType -ne "Junction") {
            throw "Expo source is a reparse point of type '$($sourceItem.LinkType)'. No changes made."
        }

        $currentTarget = [string](@($sourceItem.Target)[0])
        if ([string]::Equals(
            (Get-NormalizedPath $currentTarget),
            (Get-NormalizedPath $target),
            [System.StringComparison]::OrdinalIgnoreCase
        )) {
            if (-not (Test-Path -LiteralPath $target -PathType Container)) {
                throw "Expo junction exists but its target is missing: $target"
            }
            Write-Host "[OK] Expo junction already points to D:\Data\Expo." -ForegroundColor Green
            return
        }

        throw "Expo path already points elsewhere: $currentTarget. No changes made."
    }
}

if (Test-Path -LiteralPath $target) {
    if (Test-Path -LiteralPath $source) {
        throw "Both the Expo source and target exist as separate paths. Refusing to merge or overwrite either: $source ; $target"
    }

    New-Item -ItemType Junction -Path $source -Target $target | Out-Null
    Write-Host "[OK] Created Expo junction." -ForegroundColor Green
    return
}

if (-not (Test-Path -LiteralPath $source -PathType Container)) {
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    New-Item -ItemType Junction -Path $source -Target $target | Out-Null
    Write-Host "[OK] Created the D: target and Expo junction." -ForegroundColor Green
    return
}

# Existing ordinary source directory: copy first, verify, then rename to a backup.
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backup = "$source.pre-D-drive-$stamp"

New-Item -ItemType Directory -Path $target | Out-Null

& robocopy.exe $source $target /E /COPY:DAT /DCOPY:DAT /R:2 /W:1
$copyExit = $LASTEXITCODE
if ($copyExit -ge 8) {
    throw "Robocopy failed with exit code $copyExit. Original data remains at $source; inspect the partial target before retrying."
}

$sourceFiles = @(Get-ChildItem -LiteralPath $source -File -Force -Recurse)
$targetFiles = @(Get-ChildItem -LiteralPath $target -File -Force -Recurse)
$sourceBytes = ($sourceFiles | Measure-Object -Property Length -Sum).Sum
$targetBytes = ($targetFiles | Measure-Object -Property Length -Sum).Sum
if ($null -eq $sourceBytes) { $sourceBytes = 0 }
if ($null -eq $targetBytes) { $targetBytes = 0 }

if (($sourceFiles.Count -ne $targetFiles.Count) -or ($sourceBytes -ne $targetBytes)) {
    throw "Copy verification failed. Original data remains intact at $source. Inspect the target before retrying."
}

Rename-Item -LiteralPath $source -NewName (Split-Path -Leaf $backup)
try {
    New-Item -ItemType Junction -Path $source -Target $target | Out-Null
}
catch {
    if (-not (Test-Path -LiteralPath $source)) {
        Rename-Item -LiteralPath $backup -NewName ".expo"
    }
    throw
}

Write-Host "[OK] Expo data copied and verified." -ForegroundColor Green
Write-Host "Backup preserved at: $backup" -ForegroundColor Yellow
Write-Host "Junction target: $target" -ForegroundColor Green