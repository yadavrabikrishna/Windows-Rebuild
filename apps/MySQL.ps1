#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

. "$PSScriptRoot\..\modules\Common.ps1"

Write-Step "Verifying existing MySQL Server installation"

# Existing MySQL installation: verification only.
$serviceName = "MySQL97"
$installRoot = "D:\Apps\Database\MySQL\MySQL Server 9.7"
$binRoot = Join-Path $installRoot "bin"
$serverExe = Join-Path $binRoot "mysqld.exe"
$clientExe = Join-Path $binRoot "mysql.exe"
$adminExe = Join-Path $binRoot "mysqladmin.exe"
$configPath = "D:\Data\Databases\MySQL\MySQL Server 9.7\my.ini"

# Confirm required files exist. Do not create or initialize database files.
$dumpExe = Join-Path $binRoot "mysqldump.exe"
foreach ($file in @($serverExe, $clientExe, $adminExe, $dumpExe, $configPath)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Required MySQL file not found: $file"
    }
}

Write-OK "MySQL server, client, admin tool, and configuration file exist."
# Ensure MySQL command-line tools are available after this component runs.
Write-Step "Configuring MySQL command-line PATH"

Add-ToPath -Path $binRoot -Scope User

$currentEntries = @(
    $env:Path -split ';' |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)

$binAlreadyInProcessPath = $false
foreach ($entry in $currentEntries) {
    if ($entry.TrimEnd('\') -ieq $binRoot.TrimEnd('\')) {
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

foreach ($commandName in @("mysql", "mysqld", "mysqladmin", "mysqldump")) {
    $resolvedCommand = Get-Command $commandName -ErrorAction SilentlyContinue
    if ($null -eq $resolvedCommand) {
        throw "MySQL command '$commandName' does not resolve after PATH configuration."
    }
    Write-OK "$commandName resolves to $($resolvedCommand.Source)"
}

$mysqlVersion = & $clientExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "MySQL client version check failed: $mysqlVersion"
}
Write-Host "MySQL client: $mysqlVersion"

$dumpVersion = & $dumpExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "mysqldump version check failed: $dumpVersion"
}
Write-Host "MySQL dump:   $dumpVersion"

# Read the configured data directory without changing my.ini.
$configLines = Get-Content -LiteralPath $configPath
$dataDirEntries = @(
    $configLines | Where-Object {
        $_ -match '^\s*datadir\s*='
    }
)

if ($dataDirEntries.Count -eq 0) {
    throw "No datadir setting was found in: $configPath"
}

# MySQL may contain repeated settings. Use the last datadir entry.
$dataLine = $dataDirEntries[-1]
if ($dataLine -notmatch '^\s*datadir\s*=\s*"?([^"\r\n]+?)"?\s*$') {
    throw "Unable to parse the MySQL datadir setting: $dataLine"
}

$dataDir = $Matches[1].Trim().Replace("/", "\")

if (-not [System.IO.Path]::IsPathRooted($dataDir)) {
    throw "MySQL data directory is not an absolute path: $dataDir"
}

if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
    throw "Configured MySQL data directory does not exist: $dataDir"
}

Write-OK "Configured data directory exists: $dataDir"


# Recover the Windows service if missing, then ensure it is running.
# Never initialize, overwrite, or delete existing database files.

Write-Step "Checking MySQL Windows service"

$service = Get-CimInstance Win32_Service `
    -Filter "Name='$serviceName'" `
    -ErrorAction SilentlyContinue

if ($null -eq $service) {
    # Registering a Windows service requires an elevated PowerShell session.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)

    if (-not $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )) {
        throw "MySQL service '$serviceName' is missing. Re-run Setup-DevelopmentEnvironment.ps1 -Component MySQL from an elevated PowerShell session to register it."
    }

    Write-WarnMessage "Service '$serviceName' is missing. Registering the existing MySQL installation."

    # Keep --defaults-file first. MySQL will use the existing configuration.
    & $serverExe "--defaults-file=$configPath" --install $serviceName

    if ($LASTEXITCODE -ne 0) {
        throw "MySQL service registration failed with exit code $LASTEXITCODE. No database initialization was attempted."
    }

    # Allow Windows to publish the newly registered service.
    $service = $null
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        $service = Get-CimInstance Win32_Service `
            -Filter "Name='$serviceName'" `
            -ErrorAction SilentlyContinue

        if ($null -ne $service) {
            break
        }

        Start-Sleep -Seconds 1
    }

    if ($null -eq $service) {
        throw "MySQL reported successful registration, but Windows service '$serviceName' was not found."
    }

    Write-OK "MySQL service registered."
}

Write-Host "Service name : $($service.Name)"
Write-Host "Service state: $($service.State)"
Write-Host "Start mode   : $($service.StartMode)"
Write-Host "Run account  : $($service.StartName)"
Write-Host "Service path : $($service.PathName)"

if ($service.State -ne "Running") {
    Write-Step "Starting MySQL Windows service"

    try {
        Start-Service -Name $serviceName -ErrorAction Stop

        $serviceController = Get-Service -Name $serviceName -ErrorAction Stop
        $serviceController.WaitForStatus(
            [System.ServiceProcess.ServiceControllerStatus]::Running,
            [TimeSpan]::FromSeconds(30)
        )
    }
    catch {
        $serviceError = $_.Exception.Message

        Write-Host "`nMySQL service startup failed: $serviceError" `
            -ForegroundColor Red

        $errorLog = Join-Path $dataDir "$env:COMPUTERNAME.err"

        if (Test-Path -LiteralPath $errorLog -PathType Leaf) {
            Write-Host "`nRecent MySQL error log entries:" `
                -ForegroundColor Yellow
            Get-Content -LiteralPath $errorLog -Tail 60
        }
        else {
            Write-WarnMessage "Expected error log was not found at $errorLog. Check the log-error setting in my.ini."
        }

        throw "MySQL service '$serviceName' could not be started. Review the error output before retrying."
    }
}

$service = Get-CimInstance Win32_Service `
    -Filter "Name='$serviceName'" `
    -ErrorAction SilentlyContinue

if ($null -eq $service -or $service.State -ne "Running") {
    throw "MySQL service '$serviceName' is not running."
}

Write-Host "Service name : $($service.Name)"
Write-Host "Service state: $($service.State)"
Write-Host "Start mode   : $($service.StartMode)"
Write-Host "Run account  : $($service.StartName)"

Write-OK "MySQL Windows service is running."

$versionOutput = & $clientExe --version 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "Unable to read the MySQL client version: $versionOutput"
}

Write-Host "Client version: $versionOutput"
Write-OK "MySQL client executable runs."

# Read port settings for reporting; do not rewrite the configuration.
$portEntries = @(
    $configLines | Where-Object {
        $_ -match '^\s*port\s*='
    }
)

if ($portEntries.Count -gt 0) {
    Write-Host "Configured port setting(s):"
    foreach ($entry in $portEntries) {
        Write-Host "  $($entry.Trim())"
    }
}
else {
    Write-WarnMessage "No explicit port setting found in my.ini."
}

Write-Host "Configuration : $configPath"
Write-Host "Install root  : $installRoot"
Write-Host "Data directory: $dataDir"

Write-OK "MySQL service and installation verification completed. Existing database files were not initialized or overwritten."
