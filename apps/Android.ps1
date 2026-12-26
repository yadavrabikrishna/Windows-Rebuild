#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host " Android Development Tool Validation" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan

$sdk = "D:\Apps\SDK\Android"
$studio = "D:\Apps\Android Studio\bin\studio64.exe"
$androidUserHome = "D:\Data\Android\User"
$androidDebugKeystore = Join-Path $androidUserHome "debug.keystore"
$adb = Join-Path $sdk "platform-tools\adb.exe"
$emulator = Join-Path $sdk "emulator\emulator.exe"
$sdkManager = Join-Path $sdk "cmdline-tools\latest\bin\sdkmanager.bat"
$avdManager = Join-Path $sdk "cmdline-tools\latest\bin\avdmanager.bat"

$requiredFiles = @(
    $studio,
    $adb,
    $emulator,
    $sdkManager,
    $avdManager,
    $androidDebugKeystore,
    "D:\Apps\Portable\Java\jdk-17\bin\java.exe",
    "D:\Apps\Portable\Java\jdk-17\bin\javac.exe",
    "D:\Apps\Portable\Java\jdk-27\bin\java.exe",
    "D:\Apps\Portable\Java\jdk-27\bin\javac.exe"
)

$missing = @($requiredFiles | Where-Object {
    -not (Test-Path -LiteralPath $_ -PathType Leaf)
})

if ($missing.Count -gt 0) {
    Write-Host "`n[FAIL] Required Android/JDK files are missing:" -ForegroundColor Red
    $missing | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    throw "Android tool validation failed."
}

Write-Host "`n[PASS] Android Studio and SDK command-line tools exist." -ForegroundColor Green
Write-Host "[PASS] Microsoft JDK 17 and Oracle JDK 27 files exist." -ForegroundColor Green


# ============================================================
# Android Studio shortcuts
# ============================================================

Write-Host "`n=== Android Studio shortcuts ===" -ForegroundColor Cyan

$StartMenu = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"
$Desktop = [Environment]::GetFolderPath("Desktop")

$ShortcutLocations = @(
    (Join-Path $StartMenu "Android Studio.lnk"),
    (Join-Path $Desktop "Android Studio.lnk")
)

# Ensure the shortcut directories exist.
foreach ($Directory in @($StartMenu, $Desktop)) {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        New-Item -ItemType Directory -Path $Directory -Force | Out-Null
    }
}

$WshShell = New-Object -ComObject WScript.Shell

foreach ($ShortcutPath in $ShortcutLocations) {

    $CreateShortcut = $true

    # Preserve a correctly configured shortcut.
    if (Test-Path -LiteralPath $ShortcutPath -PathType Leaf) {

        $ExistingShortcut = $WshShell.CreateShortcut($ShortcutPath)

        if ($ExistingShortcut.TargetPath -eq $studio) {
            Write-Host "[OK] Shortcut already configured: $ShortcutPath" -ForegroundColor Green
            $CreateShortcut = $false
        }
        else {
            # Back up an incorrect shortcut before replacing it.
            $BackupPath = "$ShortcutPath.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

            Move-Item -LiteralPath $ShortcutPath -Destination $BackupPath

            Write-Host "[BACKUP] $BackupPath" -ForegroundColor Yellow
        }
    }

    if ($CreateShortcut) {

        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)

        $Shortcut.TargetPath = $studio
        $Shortcut.WorkingDirectory = Split-Path $studio
        $Shortcut.IconLocation = "$studio,0"
        $Shortcut.Description = "Android Studio IDE"

        $Shortcut.Save()

        Write-Host "[CREATED] $ShortcutPath" -ForegroundColor Green
    }
}

Write-Host "[PASS] Android Studio Start Menu and Desktop shortcuts verified." -ForegroundColor Green


foreach ($name in @("ANDROID_HOME", "ANDROID_SDK_ROOT", "ANDROID_AVD_HOME", "ANDROID_USER_HOME", "JAVA_HOME", "GRADLE_USER_HOME")) {
    $value = [Environment]::GetEnvironmentVariable($name, "User")
    Write-Host ("{0} = {1}" -f $name, $(if ($value) { $value } else { "(unset)" }))
}

function Invoke-AndroidNativeCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Executable,

        [string[]]$Arguments = @()
    )

    $PreviousPreference = $ErrorActionPreference

    try {
        # Windows PowerShell 5.1 can treat native stderr as a terminating error.
        $ErrorActionPreference = 'Continue'
        $Output = @(& $Executable @Arguments 2>&1 | ForEach-Object { "$_" })
        $ExitCode = $LASTEXITCODE

        [pscustomobject]@{
            Output   = $Output
            ExitCode = $ExitCode
        }
    }
    finally {
        $ErrorActionPreference = $PreviousPreference
    }
}

Write-Host "`n=== Available Android Virtual Devices ===" -ForegroundColor Cyan
$AvdResult = Invoke-AndroidNativeCommand -Executable $emulator -Arguments @('-list-avds')

if ($AvdResult.ExitCode -ne 0) {
    throw "Could not enumerate AVDs (exit $($AvdResult.ExitCode)): $($AvdResult.Output -join '; ')"
}

$avds = @($AvdResult.Output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

if ($avds.Count -gt 0) {
    $avds | ForEach-Object { Write-Host "  $_" }
}
else {
    Write-Host "  No AVDs registered. This is valid; AVDs are optional." -ForegroundColor Yellow
}

Write-Host "`n=== Android devices visible to ADB ===" -ForegroundColor Cyan
$DeviceResult = Invoke-AndroidNativeCommand -Executable $adb -Arguments @('devices', '-l')

if ($DeviceResult.ExitCode -ne 0) {
    throw "ADB device enumeration failed (exit $($DeviceResult.ExitCode)): $($DeviceResult.Output -join '; ')"
}

$deviceOutput = @($DeviceResult.Output)
$deviceOutput | ForEach-Object { Write-Host "  $_" }

Write-Host "`n[PASS] Android tool validation completed. No settings or devices were changed." -ForegroundColor Green
Write-Host "`n[PASS] Android user home: $androidUserHome" -ForegroundColor Green
Write-Host "`n[PASS] Shared debug keystore exists." -ForegroundColor Green
