#Requires -Version 5.1

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot 'modules\Common.ps1')

Write-Step 'MongoDB portable installation and service'

$config = Get-EnvironmentConfig

$mongoRoot = Join-Path $config.roots.portableApps 'MongoDB'
$serverBin = Join-Path $mongoRoot 'Server\9.0\bin'
$shellBin = Join-Path $mongoRoot 'Shell\bin'

$mongodExe = Join-Path $serverBin 'mongod.exe'
$mongoshExe = Join-Path $shellBin 'mongosh.exe'
$configFile = Join-Path $mongoRoot 'mongod.cfg'

$dataRoot = [string]$config.databaseData.mongodb
$dbPath = Join-Path $dataRoot 'db'
$logDir = Join-Path $dataRoot 'log'

$serviceName = 'MongoDB'
$expectedServiceAccount = 'NT AUTHORITY\NetworkService'

# Verify existing installation and persistent data before doing anything.
foreach ($file in @($mongodExe, $mongoshExe, $configFile)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Required MongoDB file is missing: $file"
    }
}

foreach ($directory in @($dbPath, $logDir)) {
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        throw "Expected existing MongoDB directory is missing: $directory. No directory or database will be initialized automatically."
    }
}

Write-Host "MongoDB root : $mongoRoot"
Write-Host "Server       : $mongodExe"
Write-Host "Shell        : $mongoshExe"
Write-Host "Config       : $configFile"
Write-Host "Data         : $dbPath"
Write-Host "Logs         : $logDir"

# Preserve the current config; reject unexpected storage, logging or network settings.
$configText = Get-Content -LiteralPath $configFile -Raw

$requiredConfigPatterns = @(
    @{ Name = 'database path'; Pattern = '(?m)^\s*dbPath:\s*D:\\Data\\Databases\\MongoDB\\db\s*$' },
    @{ Name = 'file logging'; Pattern = '(?m)^\s*destination:\s*file\s*$' },
    @{ Name = 'log file path'; Pattern = '(?m)^\s*path:\s*D:\\Data\\Databases\\MongoDB\\log\\mongod\.log\s*$' },
    @{ Name = 'MongoDB port'; Pattern = '(?m)^\s*port:\s*27017\s*$' },
    @{ Name = 'localhost binding'; Pattern = '(?m)^\s*bindIp:\s*127\.0\.0\.1\s*$' }
)

foreach ($item in $requiredConfigPatterns) {
    if ($configText -notmatch $item.Pattern) {
        throw "Unexpected MongoDB configuration for $($item.Name). Review '$configFile'; this script will not rewrite it."
    }
}

# Check executable versions.
$serverVersionOutput = @(& $mongodExe --version 2>&1)
if ($LASTEXITCODE -ne 0) {
    throw "mongod --version failed: $($serverVersionOutput -join ' ')"
}
Write-Host ($serverVersionOutput | Select-Object -First 2)

$shellVersionOutput = @(& $mongoshExe --version 2>&1)
if ($LASTEXITCODE -ne 0) {
    throw "mongosh --version failed: $($shellVersionOutput -join ' ')"
}
Write-Host "mongosh version: $($shellVersionOutput -join ' ')"

# Parse the configuration before considering service recovery.
$validationOutput = @(& $mongodExe --config $configFile --outputConfig 2>&1)
$validationExitCode = $LASTEXITCODE

if ($validationExitCode -ne 0) {
    throw "MongoDB config validation failed (exit $validationExitCode): $($validationOutput -join ' ')"
}

Write-OK 'MongoDB configuration validation passed'

# Add both executable directories using the repository's backup-aware PATH helper.
Add-ToPath -Path $serverBin -Scope User
Add-ToPath -Path $shellBin -Scope User

foreach ($pathEntry in @($serverBin, $shellBin)) {
    $present = @(
        $env:Path -split ';' | Where-Object {
            $_.TrimEnd('\') -ieq $pathEntry.TrimEnd('\')
        }
    ).Count -gt 0

    if (-not $present) {
        $env:Path = "$pathEntry;$env:Path"
    }
}

Write-OK 'MongoDB server and shell PATH entries verified'

$service = Get-CimInstance Win32_Service `
    -Filter "Name='$serviceName'" `
    -ErrorAction Stop

if ($null -eq $service) {
    Write-WarnMessage 'MongoDB service is missing. Guarded service recovery is required.'

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)

    if (-not $principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )) {
        throw 'MongoDB service is missing. Run this component from an elevated PowerShell session to recover it.'
    }

    # Do not change ACLs. Require Network Service Full Control to be present.
    foreach ($directory in @($dbPath, $logDir)) {
        $aclOutput = (& icacls.exe $directory 2>&1 | Out-String)

        if ($LASTEXITCODE -ne 0) {
            throw "Unable to inspect permissions on '$directory': $aclOutput"
        }

        if ($aclOutput -notmatch '(?i)NT AUTHORITY\\NETWORK SERVICE:\(F\)') {
            throw "Network Service Full Control was not confirmed on '$directory'. No permissions were changed and service recovery was stopped."
        }
    }

    # MongoDB must register under the existing data/config paths.
    $quotedMongod = '"' + $mongodExe + '"'
    $quotedConfig = '"' + $configFile + '"'
    $binaryPath = "$quotedMongod --config $quotedConfig --service"

    $createOutput = & "$env:SystemRoot\System32\sc.exe" create $serviceName `
    'binPath=' $binaryPath `
    'start=' 'auto' `
    'obj=' 'NT AUTHORITY\NetworkService' 2>&1

    if ($LASTEXITCODE -ne 0) {
        throw "Service registration failed: $($createOutput -join ' ')"
    }

    # Verify the newly created service identity before starting it.
    $service = Get-CimInstance Win32_Service `
        -Filter "Name='$serviceName'" `
        -ErrorAction Stop

    if ($null -eq $service) {
        throw 'Service registration returned success, but MongoDB service cannot be found.'
    }

    if ($service.StartName -ine $expectedServiceAccount) {
        throw "New service account is '$($service.StartName)', not '$expectedServiceAccount'. The service has not been started."
    }

    try {
        Set-Service -Name $serviceName -StartupType Automatic
        Start-Service -Name $serviceName
    }
    catch {
        throw "MongoDB service was registered but could not be started. Inspect the service before retrying. $($_.Exception.Message)"
    }

    $service = Get-CimInstance Win32_Service `
        -Filter "Name='$serviceName'" `
        -ErrorAction Stop
}

# Never silently replace or reconfigure a service that already exists.
if ($service.PathName -notmatch [regex]::Escape($mongodExe)) {
    throw "MongoDB service executable is unexpected: '$($service.PathName)'. The service was not changed."
}

if ($service.PathName -notmatch [regex]::Escape($configFile)) {
    throw "MongoDB service configuration path is unexpected: '$($service.PathName)'. The service was not changed."
}

if ($service.PathName -notmatch '(?i)--service(?:\s|$)') {
    throw 'MongoDB service command does not include --service. The service was not changed.'
}

if ($service.StartName -ine $expectedServiceAccount) {
    throw "MongoDB service account is '$($service.StartName)', expected '$expectedServiceAccount'. The service was not reconfigured."
}

if ($service.StartMode -ne 'Auto') {
    throw "MongoDB service startup mode is '$($service.StartMode)', expected Auto. The service was not reconfigured."
}

if ($service.State -ne 'Running') {
    throw "MongoDB service is '$($service.State)'. Check Windows service and MongoDB logs before attempting recovery."
}

Write-OK 'MongoDB service configuration and running state verified'

# Confirm that MongoDB answers a localhost ping.
$pingOutput = @(
    & $mongoshExe 'mongodb://127.0.0.1:27017/admin' `
        --quiet `
        --eval 'db.runCommand({ping:1})' 2>&1
)
$pingExitCode = $LASTEXITCODE

if (
    $pingExitCode -ne 0 -or
    (($pingOutput -join ' ') -notmatch '"?ok"?\s*:\s*1')
) {
    throw "MongoDB localhost ping failed (exit $pingExitCode): $($pingOutput -join ' ')"
}

Write-OK 'MongoDB localhost connectivity verified'
# BEGIN Windows-Rebuild MongoDB shortcut registration
# Register user shortcuts only after service and localhost connectivity checks pass.

function Set-MongoDBShortcut {
    param(
        [Parameter(Mandatory = $true)][string]$ShortcutPath,
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [string]$Arguments = '',
        [string]$WorkingDirectory = ''
    )

    if (-not (Test-Path -LiteralPath $TargetPath -PathType Leaf)) {
        throw "Cannot create shortcut; target executable is missing: $TargetPath"
    }

    $parent = Split-Path -Parent $ShortcutPath
    New-Item -ItemType Directory -Path $parent -Force | Out-Null

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $TargetPath
    $shortcut.Arguments = $Arguments
    $shortcut.WorkingDirectory = if ($WorkingDirectory) {
        $WorkingDirectory
    } else {
        Split-Path -Parent $TargetPath
    }
    $shortcut.Description = 'MongoDB command-line shell connected to the local MongoDB server'
    $shortcut.IconLocation = "$TargetPath,0"
    $shortcut.Save()

    Write-Host "Shortcut registered: $ShortcutPath"
}

$desktopPath = [Environment]::GetFolderPath('Desktop')
$userProgramsPath = [Environment]::GetFolderPath('Programs')

if ([string]::IsNullOrWhiteSpace($desktopPath) -or
    -not (Test-Path -LiteralPath $desktopPath -PathType Container)) {
    throw 'The current user Desktop could not be resolved. MongoDB shortcuts were not registered.'
}

if ([string]::IsNullOrWhiteSpace($userProgramsPath)) {
    throw 'The current user Start Menu Programs path could not be resolved.'
}

$mongoStartMenu = Join-Path $userProgramsPath 'MongoDB'
$shellArguments = 'mongodb://127.0.0.1:27017'

Set-MongoDBShortcut `
    -ShortcutPath (Join-Path $desktopPath 'MongoDB Shell.lnk') `
    -TargetPath $mongoshExe `
    -Arguments $shellArguments `
    -WorkingDirectory $shellBin

Set-MongoDBShortcut `
    -ShortcutPath (Join-Path $mongoStartMenu 'MongoDB Shell.lnk') `
    -TargetPath $mongoshExe `
    -Arguments $shellArguments `
    -WorkingDirectory $shellBin

# Compass is optional. Never install it or create a broken shortcut automatically.
$compassCandidates = @(
    'D:\Apps\Portable\MongoDB\Compass\MongoDBCompass.exe',
    (Join-Path $env:LOCALAPPDATA 'Programs\MongoDB Compass\MongoDBCompass.exe'),
    (Join-Path $env:ProgramFiles 'MongoDB Compass\MongoDBCompass.exe'),
    (Join-Path $env:ProgramFiles 'MongoDB Compass\Compass.exe')
) | Where-Object { $_ }

$uninstallKeys = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
)

$compassApps = Get-ItemProperty -Path $uninstallKeys -ErrorAction SilentlyContinue |
    Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.PSObject.Properties['DisplayName'].Value -match 'MongoDB.*Compass|Compass.*MongoDB' }

foreach ($app in $compassApps) {
    if ($app.PSObject.Properties['InstallLocation'] -and $app.PSObject.Properties['InstallLocation'].Value) {
        $compassCandidates += Join-Path $app.InstallLocation 'MongoDBCompass.exe'
        $compassCandidates += Join-Path $app.InstallLocation 'Compass.exe'
    }

    if ($app.PSObject.Properties['DisplayIcon'] -and $app.PSObject.Properties['DisplayIcon'].Value) {
        $icon = [string]$app.DisplayIcon
        if ($icon -match '^\s*"([^"]+\.exe)"') {
            $compassCandidates += $Matches[1]
        }
        elseif ($icon -match '^\s*(.+?\.exe)(?:,\d+)?\s*$') {
            $compassCandidates += $Matches[1].Trim('"')
        }
    }
}

$compassExe = $compassCandidates |
    Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } |
    Select-Object -First 1

# Reuse the existing Compass installation; never extract or reinstall it.
if ($compassExe) {
    $compassBin = Split-Path -Parent $compassExe
    Add-ToPath -Path $compassBin -Scope User

    $compassPathPresent = @(
        $env:Path -split ';' | Where-Object {
            $_.TrimEnd('\') -ieq $compassBin.TrimEnd('\')
        }
    ).Count -gt 0

    if (-not $compassPathPresent) {
        $env:Path = "$compassBin;$env:Path"
    }

    Write-OK "MongoDB Compass PATH entry verified: $compassBin"
}

if ($compassExe) {
    Set-MongoDBShortcut `
        -ShortcutPath (Join-Path $desktopPath 'MongoDB Compass.lnk') `
        -TargetPath $compassExe

    Set-MongoDBShortcut `
        -ShortcutPath (Join-Path $mongoStartMenu 'MongoDB Compass.lnk') `
        -TargetPath $compassExe
}
else {
    Write-Host 'MongoDB Compass is not installed or its executable was not detected; Compass shortcuts were skipped.' -ForegroundColor Yellow
}

Write-OK 'MongoDB Shell shortcut registration completed'
# END Windows-Rebuild MongoDB shortcut registration

Write-OK 'MongoDB component completed'