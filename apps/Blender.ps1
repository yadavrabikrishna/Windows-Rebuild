#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring portable Blender"

$config = Get-EnvironmentConfig
$blenderRoot = [string]$config.applications.blender
$blenderExe = Join-Path $blenderRoot "blender.exe"
$blenderPortable = Join-Path $blenderRoot "portable"

if (-not (Test-FileExists -Path $blenderExe)) {
    throw "Blender executable not found: $blenderExe"
}

Ensure-Directory -Path $blenderPortable

Write-OK "Blender found: $blenderExe"
Write-OK "Blender portable directory ready: $blenderPortable"

Add-ToPath -Path $blenderRoot -Scope User
Set-EnvironmentVariableSafe -Name "BLENDER_ROOT" -Value $blenderRoot -Scope User
Set-EnvironmentVariableSafe -Name "BLENDER_PATH" -Value $blenderExe -Scope User

$version = (& $blenderExe --version | Select-Object -First 1).Trim()
Write-OK "Blender verified: $version"
Write-OK "Blender configuration completed"