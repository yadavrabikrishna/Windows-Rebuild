#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "Windows optional feature: Hypervisor Platform" -ForegroundColor Cyan

$feature = Get-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -ErrorAction Stop
Write-Host "Current state: $($feature.State)"

if ([string]$feature.State -eq "Enabled") {
    Write-Host "[OK] Hypervisor Platform is already enabled." -ForegroundColor Green
    exit 0
}

if ([string]$feature.State -ne "Disabled") {
    throw "Unexpected HypervisorPlatform state '$($feature.State)'. No change made."
}

$result = Enable-WindowsOptionalFeature `
    -Online `
    -FeatureName HypervisorPlatform `
    -All `
    -NoRestart `
    -ErrorAction Stop

Write-Host "[OK] Hypervisor Platform enable request completed." -ForegroundColor Green
Write-Host "Restart needed: $($result.RestartNeeded)" -ForegroundColor Yellow

if ($result.RestartNeeded) {
    Write-Host "Restart Windows at a convenient time to complete the change." -ForegroundColor Yellow
}

Write-Host "VirtualMachinePlatform was not changed." -ForegroundColor Cyan