Set-StrictMode -Version Latest

. "$PSScriptRoot\Common.ps1"

Write-Step "Configuring development environment"

$config = Get-EnvironmentConfig

$directories = @(
    $config.roots.dev
    $config.roots.projects
    $config.roots.tools
    $config.roots.sdk
    $config.roots.data
    $config.roots.packages
    $config.roots.apps
    $config.roots.portableApps
    $config.roots.utilities
    $config.roots.backup
    $config.roots.downloads
    $config.roots.temp
    $config.roots.rebuild

    $config.packageCaches.npm
    $config.packageCaches.pnpm
    $config.packageCaches.composer
    $config.packageCaches.python
    $config.packageCaches.nuget

    $config.android.sdk
    $config.android.avd
    $config.android.gradle

    $config.databaseData.mysql
    $config.databaseData.postgresql
    $config.databaseData.mongodb
    $config.databaseData.redis

)

foreach ($directory in $directories) {
    Ensure-Directory $directory
}

Set-EnvironmentVariableSafe "DEV_ROOT" $config.roots.dev
Set-EnvironmentVariableSafe "PROJECTS" $config.roots.projects
Set-EnvironmentVariableSafe "DEV_TOOLS" $config.roots.tools
Set-EnvironmentVariableSafe "DEV_SDK" $config.roots.sdk
Set-EnvironmentVariableSafe "DEV_DATA" $config.roots.data
Set-EnvironmentVariableSafe "DEV_PACKAGES" $config.roots.packages
Set-EnvironmentVariableSafe "DEV_APPS" $config.roots.apps
Set-EnvironmentVariableSafe "DEV_BACKUP" $config.roots.backup

Set-EnvironmentVariableSafe "ANDROID_HOME" $config.android.sdk
Set-EnvironmentVariableSafe "ANDROID_SDK_ROOT" $config.android.sdk
Set-EnvironmentVariableSafe "ANDROID_AVD_HOME" $config.android.avd
Set-EnvironmentVariableSafe "GRADLE_USER_HOME" $config.android.gradle

Write-OK "Development environment configuration completed"
