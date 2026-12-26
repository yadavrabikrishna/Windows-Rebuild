
#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

. "$PSScriptRoot\..\modules\Common.ps1"

# ============================================================
# PostgreSQL 18 - Windows-Rebuild
# ============================================================
# Purpose:
#   Verify the existing portable PostgreSQL installation.
#   Restore a missing Windows service after Windows reinstall.
#
# Safety:
#   - Never runs initdb.
#   - Never reinstalls PostgreSQL.
#   - Never deletes or recreates the data cluster.
#   - Never resets database credentials.
#   - Never changes firewall rules.
#   - Never overwrites an existing service registration.
# ============================================================

Write-Step "Validating PostgreSQL 18 installation"

$installRoot = "D:\Apps\Portable\PostgreSQL\18"
$binRoot = Join-Path $installRoot "bin"
$dataRoot = "D:\Data\Databases\PostgreSQL\18\data"
$serviceName = "postgresql-x64-18"
$serviceAccount = "NT AUTHORITY\NetworkService"
$port = 5432

$requiredFiles = @(
    (Join-Path $binRoot "postgres.exe"),
    (Join-Path $binRoot "pg_ctl.exe"),
    (Join-Path $binRoot "pg_controldata.exe"),
    (Join-Path $binRoot "pg_isready.exe"),
    (Join-Path $binRoot "psql.exe"),
    (Join-Path $binRoot "pg_dump.exe"),
    (Join-Path $binRoot "pg_restore.exe"),
    (Join-Path $dataRoot "PG_VERSION"),
    (Join-Path $dataRoot "postgresql.conf"),
    (Join-Path $dataRoot "global\pg_control")
)

foreach ($file in $requiredFiles) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Required PostgreSQL file is missing: $file"
    }
}

if (-not (Test-Path -LiteralPath $dataRoot -PathType Container)) {
    throw "PostgreSQL data directory is missing: $dataRoot"
}

$clusterVersion = (
    Get-Content -LiteralPath (Join-Path $dataRoot "PG_VERSION") -Raw
).Trim()

if ($clusterVersion -ne "18") {
    throw "Expected PostgreSQL 18, but cluster version is '$clusterVersion'. No service changes made."
}

Write-OK "PostgreSQL 18 installation and cluster files are present."

# ------------------------------------------------------------
# Validate cluster control data before any service recovery.
# ------------------------------------------------------------

Write-Step "Validating existing PostgreSQL cluster"

$controlOutput = @(
    & (Join-Path $binRoot "pg_controldata.exe") $dataRoot 2>&1
)
$controlExitCode = $LASTEXITCODE

if ($controlExitCode -ne 0) {
    throw "pg_controldata failed. The existing cluster must be investigated before recovery. Output: $($controlOutput -join ' ')"
}

$controlText = $controlOutput -join "`n"

if ($controlText -notmatch '(?m)^Database system identifier:\s*(\d+)\s*$') {
    throw "Could not identify the existing cluster's system identifier. Recovery cancelled."
}

$clusterSystemIdentifier = $Matches[1]

if ($controlText -notmatch '(?m)^Database cluster state:\s*(.+?)\s*$') {
    throw "Could not determine the existing cluster state. Recovery cancelled."
}

$clusterState = $Matches[1].Trim()

Write-Host "Cluster version          : $clusterVersion"
Write-Host "Cluster system identifier: $clusterSystemIdentifier"
Write-Host "Cluster state            : $clusterState"

if ($clusterState -notin @("shut down", "in production")) {
    throw "Unexpected cluster state '$clusterState'. Automatic recovery cancelled."
}

Write-OK "Existing PostgreSQL cluster control data is readable."

# ------------------------------------------------------------
# Configure PATH, retaining the existing rebuild convention.
# ------------------------------------------------------------

Write-Step "Configuring PostgreSQL command-line PATH"

Add-ToPath -Path $binRoot -Scope User

$currentEntries = @(
    $env:Path -split ';' |
        Where-Object {
            -not [string]::IsNullOrWhiteSpace($_)
        }
)

$binAlreadyInProcessPath = $false

foreach ($entry in $currentEntries) {
    if (
        $entry.Trim().Trim('"').TrimEnd('\') -ieq
        $binRoot.TrimEnd('\')
    ) {
        $binAlreadyInProcessPath = $true
        break
    }
}

if (-not $binAlreadyInProcessPath) {
    if ([string]::IsNullOrWhiteSpace($env:Path)) {
        $env:Path = $binRoot
    }
    else {
        $env:Path = "$binRoot;$env:Path"
    }
}

$commandNames = @(
    "postgres",
    "pg_ctl",
    "psql",
    "pg_dump",
    "pg_restore"
)

foreach ($commandName in $commandNames) {
    $resolvedCommand = Get-Command $commandName -ErrorAction SilentlyContinue

    if ($null -eq $resolvedCommand) {
        throw "PostgreSQL command '$commandName' does not resolve after PATH configuration."
    }

    Write-OK "$commandName resolves to $($resolvedCommand.Source)"
}

# ------------------------------------------------------------
# Verify PostgreSQL client and backup/restore utilities.
# ------------------------------------------------------------

Write-Step "Verifying PostgreSQL client tools"

$psqlExe = Join-Path $binRoot "psql.exe"
$dumpExe = Join-Path $binRoot "pg_dump.exe"
$restoreExe = Join-Path $binRoot "pg_restore.exe"

$psqlVersion = & $psqlExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "psql version check failed: $psqlVersion"
}

if ("$psqlVersion" -notmatch 'PostgreSQL\)\s+18(?:\.|$)') {
    throw "Unexpected PostgreSQL client version: $psqlVersion"
}

$dumpVersion = & $dumpExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "pg_dump version check failed: $dumpVersion"
}

$restoreVersion = & $restoreExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "pg_restore version check failed: $restoreVersion"
}

Write-Host "psql       : $psqlVersion"
Write-Host "pg_dump    : $dumpVersion"
Write-Host "pg_restore : $restoreVersion"

Write-OK "PostgreSQL client and backup/restore tools execute successfully."

# ------------------------------------------------------------
# Detect the Windows service and recover it only when missing.
# ------------------------------------------------------------

Write-Step "Verifying PostgreSQL Windows service"

$service = Get-CimInstance Win32_Service `
    -Filter "Name='$serviceName'" `
    -ErrorAction SilentlyContinue

if ($null -eq $service) {
    Write-Host "Service is missing. Preparing registration of the existing cluster." `
        -ForegroundColor Yellow

    # Registering a Windows service requires elevation.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)

    if (-not $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )) {
        throw "The PostgreSQL service is missing. Run Setup-DevelopmentEnvironment.ps1 -Component PostgreSQL from an elevated PowerShell session to register it."
    }

    # Never register a second service if another service uses the same
    # executable/data directory combination under a different name.
    $pgCtlPath = Join-Path $binRoot "pg_ctl.exe"

    $relatedServices = @(
        Get-CimInstance Win32_Service -ErrorAction Stop |
            Where-Object {
                $_.PathName -and
                $_.PathName -match [regex]::Escape($dataRoot)
            }
    )

    if ($relatedServices.Count -gt 0) {
        $names = ($relatedServices | ForEach-Object { $_.Name }) -join ", "
        throw "Another Windows service already references this data directory: $names. Inspect it before registering '$serviceName'."
    }

    # Recheck the cluster immediately before registration.
    $preRegisterControl = @(
        & (Join-Path $binRoot "pg_controldata.exe") $dataRoot 2>&1
    )
    if ($LASTEXITCODE -ne 0) {
        throw "Cluster revalidation failed. Service registration cancelled."
    }

    $preRegisterText = $preRegisterControl -join "`n"

    if (
        $preRegisterText -notmatch
        ('(?m)^Database system identifier:\s*' +
         [regex]::Escape($clusterSystemIdentifier) + '\s*$')
    ) {
        throw "The cluster system identifier changed during validation. Registration cancelled."
    }

    if ($preRegisterText -notmatch '(?m)^Database cluster state:\s*shut down\s*$') {
        throw "The cluster is no longer confirmed shut down. Registration cancelled to avoid starting a second server."
    }

    Write-Host "Registering service against the existing data directory..." `
        -ForegroundColor Cyan

    $registerOutput = @(
        & $pgCtlPath register `
            -N $serviceName `
            -D $dataRoot `
            -S auto `
            -U $serviceAccount 2>&1
    )
    $registerExitCode = $LASTEXITCODE

    if ($registerExitCode -ne 0) {
        throw "PostgreSQL service registration failed: $($registerOutput -join ' ')"
    }

    Write-OK "Windows service registration command completed."

    $service = Get-CimInstance Win32_Service `
        -Filter "Name='$serviceName'" `
        -ErrorAction SilentlyContinue

    if ($null -eq $service) {
        throw "Service registration was reported successful, but '$serviceName' is not registered."
    }
}

# ------------------------------------------------------------
# Verify the registered service targets the intended installation.
# Do not overwrite or silently repair an existing wrong service.
# ------------------------------------------------------------

Write-Host "Service name : $($service.Name)"
Write-Host "Service state: $($service.State)"
Write-Host "Start mode   : $($service.StartMode)"
Write-Host "Run account  : $($service.StartName)"
Write-Host "Service path : $($service.PathName)"

$expectedPgCtl = Join-Path $binRoot "pg_ctl.exe"

if (
    $service.PathName -notmatch
    [regex]::Escape($expectedPgCtl)
) {
    throw "The registered service does not use the expected pg_ctl.exe. No service changes made."
}

if (
    $service.PathName -notmatch
    [regex]::Escape($dataRoot)
) {
    throw "The registered service does not reference the expected data directory. No service changes made."
}

if ($service.StartName -ine $serviceAccount) {
    throw "Service account is '$($service.StartName)', not the expected '$serviceAccount'. No account or permission changes made."
}

if ($service.StartMode -ne "Auto") {
    throw "Service startup mode is '$($service.StartMode)', not Auto. No startup configuration changes made."
}

Write-OK "Service registration points to the expected installation and existing cluster."

# ------------------------------------------------------------
# Start the service if needed.
# ------------------------------------------------------------

Write-Step "Ensuring PostgreSQL service is running"

if ($service.State -ne "Running") {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)

    if (-not $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )) {
        throw "PostgreSQL service is stopped. Run the rebuild from an elevated PowerShell session to start it."
    }

    Start-Service -Name $serviceName -ErrorAction Stop

    $service = Get-Service -Name $serviceName -ErrorAction Stop

    $service.WaitForStatus(
        [System.ServiceProcess.ServiceControllerStatus]::Running,
        [TimeSpan]::FromSeconds(30)
    )
}

$service = Get-CimInstance Win32_Service `
    -Filter "Name='$serviceName'" `
    -ErrorAction Stop

if ($service.State -ne "Running") {
    throw "PostgreSQL service did not reach the Running state."
}

Write-OK "PostgreSQL Windows service is running."

# ------------------------------------------------------------
# Verify local database readiness.
# ------------------------------------------------------------

Write-Step "Verifying PostgreSQL database readiness"

$pgIsReadyExe = Join-Path $binRoot "pg_isready.exe"
$ready = $false

for ($attempt = 1; $attempt -le 10; $attempt++) {
    $readyOutput = & $pgIsReadyExe `
        -h 127.0.0.1 `
        -p $port `
        -t 3 2>&1

    $readyExitCode = $LASTEXITCODE

    if ($readyExitCode -eq 0) {
        Write-Host ($readyOutput -join " ")
        $ready = $true
        break
    }

    Start-Sleep -Seconds 2
}

if (-not $ready) {
    throw "PostgreSQL is running as a service but is not accepting connections on 127.0.0.1:$port. Inspect PostgreSQL logs and configuration."
}

Write-OK "PostgreSQL accepts local TCP connections on port $port."

# ------------------------------------------------------------
# Summary.
# ------------------------------------------------------------

Write-Host ""
Write-Host "Installation root : $installRoot"
Write-Host "Data directory    : $dataRoot"
Write-Host "Cluster version   : $clusterVersion"
Write-Host "System identifier : $clusterSystemIdentifier"
Write-Host "Service           : $serviceName"
Write-Host "Service state     : $($service.State)"
Write-Host "Startup mode      : $($service.StartMode)"
Write-Host "Run account       : $($service.StartName)"
Write-Host "Port              : $port"
Write-Host ""

Write-OK "PostgreSQL recovery and verification completed."
