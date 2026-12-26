[CmdletBinding()]
param(
    [ValidateSet('Inspect', 'Install')]
    [string]$Action = 'Inspect'
)

$ErrorActionPreference = 'Stop'

$RebuildRoot = 'D:\Backup\Windows-Rebuild'
$InstallPath = 'D:\Apps\VisualStudio\Community2026'
$CachePath = 'D:\Packages\VisualStudio\Downloads'
$SharedPath = 'D:\Apps\VisualStudio\Shared'
$Bootstrapper = 'D:\Packages\VisualStudio\Bootstrapper\vs_community.exe'
$ConfigFile = Join-Path $RebuildRoot 'config\visual-studio.vsconfig'
$InstallerRoot = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer'
$SetupExe = Join-Path $InstallerRoot 'setup.exe'
$VsWhere = Join-Path $InstallerRoot 'vswhere.exe'
$IdePath = Join-Path $InstallPath 'Common7\IDE\devenv.exe'

function Write-Section {
    param([string]$Title)

    Write-Host "`n==> $Title" -ForegroundColor Cyan
}

function Test-Administrator {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $Principal = New-Object Security.Principal.WindowsPrincipal($Identity)

    return $Principal.IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
}

function Get-RegisteredInstallationPath {
    if (-not (Test-Path -LiteralPath $VsWhere -PathType Leaf)) {
        return $null
    }

    $Result = & $VsWhere -latest -products '*' -property installationPath 2>$null

    if ($LASTEXITCODE -ne 0 -or -not $Result) {
        return $null
    }

    return ([string]$Result).Trim()
}

Write-Section 'Visual Studio installation configuration'

Write-Host "Action       : $Action"
Write-Host "Install path : $InstallPath"
Write-Host "Cache path   : $CachePath"
Write-Host "Shared path  : $SharedPath"
Write-Host "Config file  : $ConfigFile"

if ($Action -eq 'Inspect') {
    $Checks = @(
        [PSCustomObject]@{
            Check = 'Bootstrapper'
            Path = $Bootstrapper
            Exists = Test-Path -LiteralPath $Bootstrapper -PathType Leaf
        }
        [PSCustomObject]@{
            Check = 'VS configuration'
            Path = $ConfigFile
            Exists = Test-Path -LiteralPath $ConfigFile -PathType Leaf
        }
        [PSCustomObject]@{
            Check = 'Installer setup'
            Path = $SetupExe
            Exists = Test-Path -LiteralPath $SetupExe -PathType Leaf
        }
        [PSCustomObject]@{
            Check = 'vswhere'
            Path = $VsWhere
            Exists = Test-Path -LiteralPath $VsWhere -PathType Leaf
        }
        [PSCustomObject]@{
            Check = 'Visual Studio IDE'
            Path = $IdePath
            Exists = Test-Path -LiteralPath $IdePath -PathType Leaf
        }
    )

    $Checks | Format-Table Check, Exists, Path -AutoSize

    if (Test-Path -LiteralPath $VsWhere -PathType Leaf) {
        Write-Host "`nRegistered Visual Studio instances:" -ForegroundColor Cyan
        & $VsWhere -all -products '*' -format json
    }

    return
}

Write-Section 'Pre-installation checks'

if (-not (Test-Administrator)) {
    throw 'Run PowerShell as Administrator, then run this script again with -Action Install.'
}

foreach ($Directory in @(
    'D:\Apps\VisualStudio',
    $CachePath,
    $SharedPath
)) {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) {
        New-Item -ItemType Directory -Path $Directory -Force |
            Out-Null
    }
}

if (-not (Test-Path -LiteralPath $Bootstrapper -PathType Leaf)) {
    throw "Visual Studio bootstrapper not found: $Bootstrapper"
}

if (-not (Test-Path -LiteralPath $ConfigFile -PathType Leaf)) {
    throw "Visual Studio configuration not found: $ConfigFile"
}

try {
    $null = Get-Content -LiteralPath $ConfigFile -Raw |
        ConvertFrom-Json -ErrorAction Stop
}
catch {
    throw "The Visual Studio .vsconfig file is not valid JSON: $($_.Exception.Message)"
}

Write-Host '[OK] Bootstrapper exists.'
Write-Host '[OK] Component configuration is valid JSON.'

$RegisteredPath = Get-RegisteredInstallationPath

if ($RegisteredPath -and
    $RegisteredPath.TrimEnd('\') -ieq $InstallPath.TrimEnd('\') -and
    (Test-Path -LiteralPath $IdePath -PathType Leaf)) {
    Write-Host '[OK] Visual Studio is already installed at the target path.'
    Write-Host 'The installer will apply the configured component selection.'
}

Write-Section 'Installing Visual Studio'

$Arguments = @(
    '--installPath'
    "`"$InstallPath`""
    '--path'
    "cache=`"$CachePath`""
    '--path'
    "shared=`"$SharedPath`""
    '--config'
    "`"$ConfigFile`""
    '--wait'
    '--norestart'
)

$Process = Start-Process `
    -FilePath $Bootstrapper `
    -ArgumentList $Arguments `
    -Wait `
    -PassThru

$ExitCode = $Process.ExitCode

if ($ExitCode -notin @(0, 3010)) {
    throw "Visual Studio installer failed with exit code $ExitCode."
}

if ($ExitCode -eq 3010) {
    Write-Warning 'Visual Studio requests a restart to finish installation.'
}

Write-Section 'Verifying installation registration'

if (-not (Test-Path -LiteralPath $VsWhere -PathType Leaf)) {
    throw "Visual Studio installer completed, but vswhere was not found: $VsWhere"
}

$InstancesJson = & $VsWhere -all -products '*' -format json -utf8

if ($LASTEXITCODE -ne 0) {
    throw 'Unable to query Visual Studio installation registration.'
}

$Instances = @($InstancesJson | ConvertFrom-Json)

$Instance = $Instances |
    Where-Object {
        $_.installationPath.TrimEnd('\') -ieq $InstallPath.TrimEnd('\') -and
        $_.isComplete -eq $true
    } |
    Select-Object -First 1

if (-not $Instance) {
    throw "Installation finished, but a complete registered instance was not found at $InstallPath."
}

if (-not (Test-Path -LiteralPath $IdePath -PathType Leaf)) {
    throw "Visual Studio registration exists, but devenv.exe is missing: $IdePath"
}

Write-Host '[OK] Visual Studio is registered and complete.' -ForegroundColor Green
Write-Host "Version : $($Instance.installationVersion)"
Write-Host "IDE     : $IdePath"
Write-Host "Path    : $($Instance.installationPath)"

Write-Section 'Installation completed'

if ($ExitCode -eq 3010) {
    Write-Host 'Restart Windows before running the final validation.'
}
else {
    Write-Host 'Run Setup-DevelopmentEnvironment.ps1 -Component VisualStudio to validate the toolchain.'
}

