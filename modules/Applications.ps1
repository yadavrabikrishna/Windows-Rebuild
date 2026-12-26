#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Registering applications"

$config = Get-EnvironmentConfig

$applicationsConfigPath = Join-Path `
    $RebuildRoot `
    "config\applications.json"

if (-not (Test-Path -LiteralPath $applicationsConfigPath -PathType Leaf)) {
    throw "Application registry not found: $applicationsConfigPath"
}

$applicationConfig = Get-Content `
    -LiteralPath $applicationsConfigPath `
    -Raw |
    ConvertFrom-Json

if ($null -eq $applicationConfig.applications) {
    throw "Application registry contains no applications."
}

$launcherRoot = Join-Path `
    $config.roots.utilities `
    "Launchers"

Ensure-Directory $launcherRoot

$startMenuRoot = Join-Path `
    $env:APPDATA `
    "Microsoft\Windows\Start Menu\Programs\Windows-Rebuild"

Ensure-Directory $startMenuRoot

Write-Host "Application registry : $applicationsConfigPath"
Write-Host "Launcher directory   : $launcherRoot"
Write-Host "Start Menu directory : $startMenuRoot"

$wshShell = New-Object -ComObject WScript.Shell

foreach ($application in @($applicationConfig.applications)) {

    Write-Host ""
    Write-Step "Processing $($application.name)"

    if ([string]::IsNullOrWhiteSpace($application.id)) {
        throw "Application entry has no id."
    }

    if ([string]::IsNullOrWhiteSpace($application.name)) {
        throw "Application '$($application.id)' has no name."
    }

    if ([string]::IsNullOrWhiteSpace($application.root)) {
        throw "Application '$($application.id)' has no root."
    }

    $root = [Environment]::ExpandEnvironmentVariables(
        $application.root
    )

    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "Application root not found: $root"
    }

    Write-Host "Root: $root"

    if ($null -eq $application.launch) {
        Write-WarnMessage `
            "No launch configuration for $($application.name)"
    }
    else {

        if ($application.launch.enabled -eq $true) {

            if ([string]::IsNullOrWhiteSpace(
                $application.launch.executable
            )) {
                throw "Launch executable missing for $($application.name)."
            }

            if ([string]::IsNullOrWhiteSpace(
                $application.launch.launcherCommand
            )) {
                throw "Launcher command missing for $($application.name)."
            }

            $executablePath = Join-Path `
                $root `
                $application.launch.executable

            Write-Host "Launch executable: $executablePath"

            if (-not (Test-Path `
                -LiteralPath $executablePath `
                -PathType Leaf
            )) {
                throw "Launch executable not found: $executablePath"
            }

            Write-OK "Launch executable verified"

            if ($application.launch.launcher -eq $true) {

                $launcherName = "$($application.launch.launcherCommand).cmd"

                $launcherPath = Join-Path `
                    $launcherRoot `
                    $launcherName

                $launcherContent = @"
@echo off
"$executablePath" %*
"@

                Set-Content `
                    -LiteralPath $launcherPath `
                    -Value $launcherContent `
                    -Encoding ASCII

                Write-OK "Launcher created: $launcherPath"
            }

            if ($application.launch.startMenu -eq $true) {

                $shortcutName = "$($application.launch.name).lnk"

                $shortcutPath = Join-Path `
                    $startMenuRoot `
                    $shortcutName

                $shortcut = $wshShell.CreateShortcut(
                    $shortcutPath
                )

                $shortcut.TargetPath = $executablePath
                $shortcut.WorkingDirectory = $root
                $shortcut.Description = $application.launch.name
                $shortcut.IconLocation = "$executablePath,0"

                $shortcut.Save()

                Write-OK "Start Menu shortcut created: $shortcutName"
            }
        }
    }

    if ($null -eq $application.cli) {
        Write-WarnMessage `
            "No CLI configuration for $($application.name)"
    }
    elseif ($application.cli.enabled -eq $true) {

        if ([string]::IsNullOrWhiteSpace(
            $application.cli.command
        )) {
            throw "CLI command missing for $($application.name)."
        }

        if ([string]::IsNullOrWhiteSpace(
            $application.cli.path
        )) {
            throw "CLI PATH missing for $($application.name)."
        }

        $cliPath = [Environment]::ExpandEnvironmentVariables(
            $application.cli.path
        )

        Write-Host "CLI command: $($application.cli.command)"
        Write-Host "CLI path   : $cliPath"

        if (-not (Test-Path `
            -LiteralPath $cliPath `
            -PathType Container
        )) {
            throw "CLI path not found: $cliPath"
        }

        Write-OK "CLI path verified"
    }
}

[System.Runtime.InteropServices.Marshal]::ReleaseComObject(
    $wshShell
) | Out-Null

# Existing launchers and shortcuts are preserved.
# Do not remove artifacts merely because they are absent from the registry.Write-Host ""
Write-OK "Application registration completed"

Write-Host ""
Write-Host "Registered applications:" -ForegroundColor Green

foreach ($application in @($applicationConfig.applications)) {
    Write-Host "  $($application.name)" -ForegroundColor Green
}

Write-Host ""
Write-Host "Start Menu:"
Write-Host "  $startMenuRoot"

Write-Host ""
Write-Host "Launchers:"
Write-Host "  $launcherRoot"

