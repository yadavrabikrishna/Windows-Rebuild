#requires -Version 5.1
<#
.SYNOPSIS
    Read-only Docker Desktop verification and Windows-rebuild readiness check.
.DESCRIPTION
    Verifies the Docker Desktop installation, CLI, Windows/WSL prerequisites,
    configured data-root presence, Docker contexts/engine, and Compose availability.
    This script intentionally does not install, start, stop, repair, reset, prune,
    move, delete, or modify Docker resources or WSL virtual disks.
#>
[CmdletBinding()]
param(
    [switch]$Quiet,
    [switch]$SkipWslDetails,
    [switch]$SkipEngineChecks
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

$ScriptPath = $MyInvocation.MyCommand.Path
$RebuildRoot = Split-Path -Parent (Split-Path -Parent $ScriptPath)
$CommonPath = Join-Path $RebuildRoot 'modules\Common.ps1'
if (Test-Path -LiteralPath $CommonPath -PathType Leaf) {
    try { . $CommonPath } catch { Write-Warning "Could not load Common.ps1: $($_.Exception.Message)" }
}

# Defaults match config\applications.json and the established D: data layout.
$DockerInstallRoot = 'D:\Apps\Docker\Docker'
$DockerDesktopExe = Join-Path $DockerInstallRoot 'Docker Desktop.exe'
$DockerCli = Join-Path $DockerInstallRoot 'resources\bin\docker.exe'
$DockerDataRoot = 'D:\Data\Docker'
$N8nComposeRoot = 'D:\Dev\Projects\Docker\n8n'

$script:Results = [System.Collections.Generic.List[object]]::new()
function Add-Check {
    param([string]$Name, [ValidateSet('PASS','WARN','FAIL','INFO')][string]$Status, [string]$Detail)
    $item = [pscustomobject]@{ Status = $Status; Check = $Name; Detail = $Detail }
    $script:Results.Add($item)
    $color = switch ($Status) { 'PASS' { 'Green' } 'WARN' { 'Yellow' } 'FAIL' { 'Red' } default { 'Cyan' } }
    if (-not $Quiet) { Write-Host ('[{0}] {1}: {2}' -f $Status, $Name, $Detail) -ForegroundColor $color }
    try {
        if (Get-Command Write-RebuildLog -ErrorAction SilentlyContinue) {
            Write-RebuildLog -Message ("Docker check [{0}] {1}: {2}" -f $Status, $Name, $Detail)
        }
    } catch { }
}
function Test-CommandExists {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}
function Invoke-ReadOnlyCommand {
    param([string]$FilePath, [string[]]$Arguments, [int]$TimeoutSeconds = 15)
    # Only used for read-only diagnostics. Never invokes lifecycle/mutation commands.
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        $psi.Arguments = ($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"','\"') + '"' } else { $_ } }) -join ' '
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $psi
        [void]$process.Start()
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill() } catch { }
            return [pscustomobject]@{ ExitCode = 124; Output = ''; Error = "Timed out after $TimeoutSeconds seconds." }
        }
        return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdoutTask.Result.Trim(); Error = $stderrTask.Result.Trim() }
    } catch {
        return [pscustomobject]@{ ExitCode = 1; Output = ''; Error = $_.Exception.Message }
    }
}

if (-not $Quiet) {
    Write-Host "`n=== Docker Desktop: Windows-Rebuild Readiness Check (READ-ONLY) ===" -ForegroundColor Cyan
    Write-Host 'No install, start/stop, repair, reset, prune, move, delete, or data changes will be performed.' -ForegroundColor DarkGray
}

# Paths and expected configuration
Add-Check 'Install root' $(if (Test-Path -LiteralPath $DockerInstallRoot -PathType Container) { 'PASS' } else { 'WARN' }) $DockerInstallRoot
Add-Check 'Docker Desktop executable' $(if (Test-Path -LiteralPath $DockerDesktopExe -PathType Leaf) { 'PASS' } else { 'WARN' }) $DockerDesktopExe
Add-Check 'Docker CLI executable' $(if (Test-Path -LiteralPath $DockerCli -PathType Leaf) { 'PASS' } else { 'WARN' }) $DockerCli
Add-Check 'Persistent data root' $(if (Test-Path -LiteralPath $DockerDataRoot -PathType Container) { 'PASS' } else { 'WARN' }) $DockerDataRoot

if (Test-Path -LiteralPath $DockerDataRoot -PathType Container) {
    foreach ($child in @('Backup','disk','main','n8n','Projects','Volumes')) {
        $path = Join-Path $DockerDataRoot $child
        if (Test-Path -LiteralPath $path -PathType Container) { Add-Check "Data folder: $child" 'PASS' $path }
        else { Add-Check "Data folder: $child" 'INFO' 'Not present; no changes made.' }
    }
    try {
        $vhdx = @(Get-ChildItem -LiteralPath $DockerDataRoot -Filter '*.vhdx' -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 10)
        if ($vhdx.Count -gt 0) {
            Add-Check 'Virtual disk files' 'INFO' ("Found {0}+ VHDX file(s); files were not opened or modified." -f $vhdx.Count)
        } else {
            Add-Check 'Virtual disk files' 'INFO' 'No VHDX found directly under this data root. Docker may store WSL disks elsewhere.'
        }
    } catch { Add-Check 'Virtual disk scan' 'WARN' $_.Exception.Message }
}

# Registry metadata is evidence of registration, not a trigger for repair.
$registryCandidates = @(
    'HKLM:\SOFTWARE\Docker Inc.\Docker Desktop',
    'HKCU:\SOFTWARE\Docker Inc.\Docker Desktop',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Docker Desktop',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Docker Desktop'
)
$registryFound = $false
foreach ($key in $registryCandidates) {
    if (Test-Path -LiteralPath $key) {
        $registryFound = $true
        try {
            $props = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            $location = if ($props.InstallLocation) { [string]$props.InstallLocation } elseif ($props.DisplayIcon) { [string]$props.DisplayIcon } else { $key }
            Add-Check 'Registry registration' 'PASS' ("$key | $location")
        } catch { Add-Check 'Registry registration' 'INFO' $key }
    }
}
if (-not $registryFound) {
    Add-Check 'Registry registration' 'WARN' 'Docker Desktop registration was not found in common registry locations; files may still exist on D:.'
}

# Windows features are queried only; no Enable-WindowsOptionalFeature/WSL install commands.
if (Test-CommandExists 'Get-WindowsOptionalFeature') {
    foreach ($feature in @('Microsoft-Windows-Subsystem-Linux','VirtualMachinePlatform')) {
        try {
            $f = Get-WindowsOptionalFeature -Online -FeatureName $feature -ErrorAction Stop
            $status = if ($f.State -eq 'Enabled') { 'PASS' } else { 'WARN' }
            Add-Check "Windows feature: $feature" $status ([string]$f.State)
        } catch { Add-Check "Windows feature: $feature" 'WARN' $_.Exception.Message }
    }
} else { Add-Check 'Windows feature inspection' 'WARN' 'Get-WindowsOptionalFeature is unavailable; run from an elevated PowerShell to inspect Windows features.' }

$wslExe = Join-Path $env:WINDIR 'System32\wsl.exe'
if (Test-Path -LiteralPath $wslExe -PathType Leaf) {
    $wslStatus = Invoke-ReadOnlyCommand -FilePath $wslExe -Arguments @('--status') -TimeoutSeconds 15
    if ($wslStatus.ExitCode -eq 0) { Add-Check 'WSL status' 'PASS' (($wslStatus.Output -replace '\r?\n','; ') -replace '\s+',' ').Trim() }
    else { Add-Check 'WSL status' 'WARN' $(if ($wslStatus.Error) { $wslStatus.Error } else { $wslStatus.Output }) }
    if (-not $SkipWslDetails) {
        $wslList = Invoke-ReadOnlyCommand -FilePath $wslExe -Arguments @('--list','--verbose') -TimeoutSeconds 20
        if ($wslList.ExitCode -eq 0) { Add-Check 'WSL distributions' 'INFO' (($wslList.Output -replace '\r?\n','; ') -replace '\s+',' ').Trim() }
        else { Add-Check 'WSL distributions' 'WARN' $(if ($wslList.Error) { $wslList.Error } else { $wslList.Output }) }
    }
} else { Add-Check 'WSL executable' 'WARN' "Not found at $wslExe" }

# CLI is queried from the configured install path first; PATH fallback is diagnostic only.
$cliPath = if (Test-Path -LiteralPath $DockerCli -PathType Leaf) { $DockerCli } else { $null }
if (-not $cliPath) {
    $dockerCommand = Get-Command 'docker.exe' -ErrorAction SilentlyContinue
    if ($dockerCommand) { $cliPath = $dockerCommand.Source }
}
if ($cliPath) {
    $version = Invoke-ReadOnlyCommand -FilePath $cliPath -Arguments @('--version') -TimeoutSeconds 10
    if ($version.ExitCode -eq 0) { Add-Check 'Docker CLI version' 'PASS' $version.Output } else { Add-Check 'Docker CLI version' 'WARN' $version.Error }
    $compose = Invoke-ReadOnlyCommand -FilePath $cliPath -Arguments @('compose','version','--short') -TimeoutSeconds 10
    if ($compose.ExitCode -eq 0) { Add-Check 'Docker Compose plugin' 'PASS' $compose.Output } else { Add-Check 'Docker Compose plugin' 'WARN' $(if ($compose.Error) { $compose.Error } else { $compose.Output }) }

    if (-not $SkipEngineChecks) {
        $context = Invoke-ReadOnlyCommand -FilePath $cliPath -Arguments @('context','show') -TimeoutSeconds 10
        if ($context.ExitCode -eq 0) { Add-Check 'Docker context' 'INFO' $context.Output } else { Add-Check 'Docker context' 'WARN' $(if ($context.Error) { $context.Error } else { $context.Output }) }
        $info = Invoke-ReadOnlyCommand -FilePath $cliPath -Arguments @('info','--format','{{.ServerVersion}}|{{.OperatingSystem}}|{{.DockerRootDir}}') -TimeoutSeconds 20
        if ($info.ExitCode -eq 0 -and $info.Output) {
            $parts = $info.Output -split '\|', 3
            Add-Check 'Docker engine' 'PASS' ("ServerVersion={0}; OS={1}; EngineRoot={2}" -f $parts[0],$parts[1],$parts[2])
        } else {
            Add-Check 'Docker engine' 'WARN' 'Docker CLI is present, but the engine is not responding. No start/recovery action was attempted.'
            if ($info.Error) { Add-Check 'Engine diagnostic' 'INFO' $info.Error }
        }
    }
} else {
    Add-Check 'Docker CLI' 'WARN' 'docker.exe was not found at the configured path or on PATH.'
    if (-not $SkipEngineChecks) { Add-Check 'Docker engine' 'WARN' 'Skipped because no Docker CLI was found.' }
}

# Verify the known n8n Compose files only if present; config command does not start containers.
$composeBase = Join-Path $N8nComposeRoot 'compose.yml'
$composeMedia = Join-Path $N8nComposeRoot 'compose.media.yml'
if ((Test-Path -LiteralPath $composeBase -PathType Leaf) -and (Test-Path -LiteralPath $composeMedia -PathType Leaf) -and $cliPath) {
    $composeConfig = Invoke-ReadOnlyCommand -FilePath $cliPath -Arguments @('compose','-f',$composeBase,'-f',$composeMedia,'config','--quiet') -TimeoutSeconds 30
    if ($composeConfig.ExitCode -eq 0) { Add-Check 'n8n Compose configuration' 'PASS' 'Base and media overlay validate; containers were not started or changed.' }
    else { Add-Check 'n8n Compose configuration' 'WARN' $(if ($composeConfig.Error) { $composeConfig.Error } else { $composeConfig.Output }) }
} elseif (Test-Path -LiteralPath $N8nComposeRoot -PathType Container) {
    Add-Check 'n8n Compose configuration' 'INFO' 'Known project folder exists, but both compose.yml and compose.media.yml were not found; no files were changed.'
} else {
    Add-Check 'n8n Compose configuration' 'INFO' 'Known n8n Compose folder is absent; generic Docker checks continue.'
}

$passCount = @($script:Results | Where-Object Status -eq 'PASS').Count
$warnCount = @($script:Results | Where-Object Status -eq 'WARN').Count
$failCount = @($script:Results | Where-Object Status -eq 'FAIL').Count
if (-not $Quiet) {
    Write-Host "`n=== Summary ===" -ForegroundColor Cyan
    Write-Host ("PASS: {0} | WARN: {1} | FAIL: {2}" -f $passCount,$warnCount,$failCount)
    Write-Host 'Safety: read-only diagnostics only. No Docker lifecycle or data operation was run.' -ForegroundColor DarkGray
    if ($warnCount -gt 0) {
        Write-Host "`nRecovery guidance:" -ForegroundColor Yellow
        Write-Host '1. Confirm D: is mounted and the configured Docker files/data are present.'
        Write-Host '2. If Windows was freshly reinstalled, inspect the warnings for missing registration, WSL, or Windows features.'
        Write-Host '3. Restore Windows-side Docker Desktop registration using the official installer only after reviewing the current data/WSL layout; do not reset or factory-clean existing data.'
        Write-Host '4. Once Docker Desktop is intentionally available, rerun this check and separately verify existing containers and volumes.'
    }
}

# Return structured results for callers that dot-source/invoke this script.
$script:Results
