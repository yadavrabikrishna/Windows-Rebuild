#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring portable PHP"

$config = Get-EnvironmentConfig

$phpRoot = $config.applications.php
$phpExecutable = Join-Path $phpRoot "php.exe"
$phpIni = Join-Path $phpRoot "php.ini"

Write-Host "PHP root         : $phpRoot"
Write-Host "PHP executable   : $phpExecutable"
Write-Host "PHP configuration: $phpIni"

# ------------------------------------------------------------
# Microsoft Visual C++ Redistributable prerequisite
# ------------------------------------------------------------

Write-Step "Checking Microsoft Visual C++ x64 runtime"

$system32 = Join-Path $env:WINDIR "System32"

$requiredVcRuntimeDlls = @(
    "vcruntime140.dll"
    "vcruntime140_1.dll"
    "msvcp140.dll"
)

$missingVcRuntimeDlls = @()

foreach ($dllName in $requiredVcRuntimeDlls) {
    $dllPath = Join-Path $system32 $dllName

    if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) {
        $missingVcRuntimeDlls += $dllName
    }
}

if ($missingVcRuntimeDlls.Count -eq 0) {

    Write-OK "Microsoft Visual C++ x64 runtime already installed"

}
else {

    Write-Warning (
        "Required Visual C++ runtime DLL(s) missing: " +
        ($missingVcRuntimeDlls -join ", ")
    )

    # Derive the installer location from the configured Downloads root.
    # This keeps the rebuild independent of the Windows username.
    $downloadsRoot = $config.roots.downloads
    $installerDirectory = Join-Path $downloadsRoot "Installers"
    $vcRedistInstaller = Join-Path $installerDirectory "VC_redist.x64.exe"

    Write-Host "VC++ installer   : $vcRedistInstaller"

    if (-not (Test-Path -LiteralPath $vcRedistInstaller -PathType Leaf)) {
        throw @"
Microsoft Visual C++ x64 Redistributable is required by this PHP build.

Required DLLs are missing:
$($missingVcRuntimeDlls -join "`n")

Expected installer:
$vcRedistInstaller

Place the official Microsoft VC_redist.x64.exe installer at that location
and run the PHP component again.
"@
    }

    Write-OK "VC++ x64 installer found"

    Write-Step "Installing Microsoft Visual C++ x64 runtime"

    $vcProcess = Start-Process `
        -FilePath $vcRedistInstaller `
        -Wait `
        -PassThru

    $vcExitCode = $vcProcess.ExitCode

    # Standard successful VC++ Redistributable exit codes:
    #   0    = installation succeeded
    #   3010 = installation succeeded; reboot required
    if (($vcExitCode -ne 0) -and ($vcExitCode -ne 3010)) {
        throw "Microsoft Visual C++ x64 Redistributable installation failed. Exit code: $vcExitCode"
    }

    if ($vcExitCode -eq 3010) {
        Write-Warning "VC++ Redistributable installed successfully, but Windows reports that a reboot is required."
    }
    else {
        Write-OK "Microsoft Visual C++ x64 runtime installation completed"
    }

    Write-Step "Verifying Microsoft Visual C++ x64 runtime"

    $missingVcRuntimeDlls = @()

    foreach ($dllName in $requiredVcRuntimeDlls) {
        $dllPath = Join-Path $system32 $dllName

        if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) {
            $missingVcRuntimeDlls += $dllName
        }
    }

    if ($missingVcRuntimeDlls.Count -ne 0) {
        throw @"
Microsoft Visual C++ x64 Redistributable installation completed,
but required runtime DLL(s) are still missing:

$($missingVcRuntimeDlls -join "`n")

Windows may require a restart before PHP can be executed.
"@
    }

    Write-OK "Microsoft Visual C++ x64 runtime verified"
}

# ------------------------------------------------------------
# PHP installation
# ------------------------------------------------------------

Write-Step "Verifying PHP installation"

if (-not (Test-DirectoryExists -Path $phpRoot)) {
    throw "Portable PHP directory not found: $phpRoot"
}

if (-not (Test-FileExists -Path $phpExecutable)) {
    throw "PHP executable not found: $phpExecutable"
}

Write-OK "PHP executable verified"

# ------------------------------------------------------------
# PHP configuration
# ------------------------------------------------------------

Write-Step "Checking PHP configuration"

if (-not (Test-FileExists -Path $phpIni)) {
    throw "php.ini not found: $phpIni"
}

Write-OK "php.ini found"

# ------------------------------------------------------------
# PHP version
# ------------------------------------------------------------

Write-Step "Checking PHP version"

$phpVersionOutput = @(
    & $phpExecutable --version 2>&1
)

$phpExitCode = $LASTEXITCODE

if ($phpExitCode -ne 0) {
    throw "PHP version check failed. Exit code: $phpExitCode"
}

$phpVersionText = (
    $phpVersionOutput |
    ForEach-Object { $_.ToString().Trim() } |
    Where-Object { $_ -match "^PHP\s" } |
    Select-Object -First 1
)

if ([string]::IsNullOrWhiteSpace($phpVersionText)) {
    throw "Unable to determine PHP version."
}

Write-OK $phpVersionText

# ------------------------------------------------------------
# PHP PATH
# ------------------------------------------------------------

Write-Step "Adding PHP to User PATH"

Add-ToPath `
    -Path $phpRoot `
    -Scope User

# ------------------------------------------------------------
# PHP environment variables
# ------------------------------------------------------------

Write-Step "Setting PHP environment variables"

Set-EnvironmentVariableSafe `
    -Name "PHP_ROOT" `
    -Value $phpRoot `
    -Scope User

# ------------------------------------------------------------
# Final verification
# ------------------------------------------------------------

Write-Step "Verifying PHP installation"

if (-not (Test-FileExists -Path $phpExecutable)) {
    throw "PHP executable disappeared during configuration."
}

Write-OK "Portable PHP executable verified"
Write-OK "PHP PATH configured"
Write-OK "PHP_ROOT configured"
Write-OK "PHP Visual C++ runtime dependency verified"

Write-Host ""
Write-Host "Portable PHP configuration completed." -ForegroundColor Green
Write-Host "Version : $phpVersionText" -ForegroundColor Green
Write-Host "Location: $phpRoot" -ForegroundColor Green