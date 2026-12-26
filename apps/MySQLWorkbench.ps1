
#Requires -Version 5.1

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# MySQL Workbench installation on D:
$InstallPath = 'D:\Apps\Database\MySQL\MySQL Workbench 26.7.0'
$Executable = Join-Path $InstallPath 'MySQL Workbench.exe'

# Resolve shortcuts for the current Windows user.
$DesktopPath = [Environment]::GetFolderPath('Desktop')
$StartMenuPath = Join-Path ([Environment]::GetFolderPath('ApplicationData')) `
    'Microsoft\Windows\Start Menu\Programs\Windows-Rebuild'

$ShortcutName = 'MySQL Workbench 26.7.0.lnk'

Write-Host "`n=== MySQL Workbench shortcut setup ===" -ForegroundColor Cyan

# The application must already exist on D:.
if (-not (Test-Path -LiteralPath $Executable -PathType Leaf)) {
    throw "MySQL Workbench executable not found: $Executable"
}

# Ensure the current user's shortcut locations exist.
foreach ($Directory in @($DesktopPath, $StartMenuPath)) {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        New-Item -ItemType Directory -Path $Directory -Force |
            Out-Null
    }
}

# Create or refresh the Desktop and Start Menu shortcuts.
$WshShell = New-Object -ComObject WScript.Shell

try {
    $ShortcutTargets = @(
        (Join-Path $DesktopPath $ShortcutName),
        (Join-Path $StartMenuPath $ShortcutName)
    )

    foreach ($ShortcutPath in $ShortcutTargets) {
        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)
        $Shortcut.TargetPath = $Executable
        $Shortcut.WorkingDirectory = $InstallPath
        $Shortcut.IconLocation = "$Executable,0"
        $Shortcut.Description = 'Launch MySQL Workbench 26.7.0'
        $Shortcut.Save()

        if (-not (Test-Path -LiteralPath $ShortcutPath -PathType Leaf)) {
            throw "Shortcut creation failed: $ShortcutPath"
        }

        Write-Host "[OK] $ShortcutPath" -ForegroundColor Green
    }
}
finally {
    if ($null -ne $WshShell) {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject(
            $WshShell
        )
    }
}

Write-Host "`nMySQL Workbench shortcuts are ready." -ForegroundColor Green
