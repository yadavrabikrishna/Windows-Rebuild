#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring portable Composer"

$config = Get-EnvironmentConfig

$composerRoot = $config.applications.composer
$phpRoot = $config.applications.php
$phpExecutable = Join-Path $phpRoot "php.exe"
$composerPhar = Join-Path $composerRoot "composer.phar"
$composerCmd = Join-Path $composerRoot "composer.cmd"
$composerCache = $config.packageCaches.composer

$composerHome = Join-Path $composerRoot "global"
$composerGlobalBin = Join-Path $composerHome "vendor\bin"

Write-Host "Composer root       : $composerRoot"
Write-Host "Composer PHAR       : $composerPhar"
Write-Host "Composer command    : $composerCmd"
Write-Host "PHP root            : $phpRoot"
Write-Host "PHP executable      : $phpExecutable"
Write-Host "Composer cache      : $composerCache"
Write-Host "Composer home       : $composerHome"
Write-Host "Composer global bin : $composerGlobalBin"

Write-Step "Verifying Composer installation"

if (-not (Test-DirectoryExists -Path $composerRoot)) {
throw "Portable Composer directory not found: $composerRoot"
}

if (-not (Test-FileExists -Path $composerPhar)) {
throw "Composer PHAR not found: $composerPhar"
}

if (-not (Test-FileExists -Path $composerCmd)) {
throw "Composer command wrapper not found: $composerCmd"
}

Write-OK "Composer directory verified"
Write-OK "Composer PHAR verified"
Write-OK "Composer command wrapper verified"

Write-Step "Verifying PHP dependency"

if (-not (Test-DirectoryExists -Path $phpRoot)) {
throw "Portable PHP directory not found: $phpRoot"
}

if (-not (Test-FileExists -Path $phpExecutable)) {
throw "PHP executable not found: $phpExecutable"
}

Write-OK "Portable PHP executable verified"

Write-Step "Creating portable Composer directories"

Ensure-Directory $composerHome
Ensure-Directory $composerGlobalBin
Ensure-Directory $composerCache

Write-OK "Composer global directory ready"
Write-OK "Composer global bin directory ready"
Write-OK "Composer cache directory ready"

Write-Step "Checking Composer version"

$verificationDirectory = Join-Path $env:TEMP "Windows-Rebuild-Composer"

if (Test-Path -LiteralPath $verificationDirectory) {
Remove-Item -LiteralPath $verificationDirectory -Recurse -Force
}

New-Item -ItemType Directory -Path $verificationDirectory -Force | Out-Null

$stdoutFile = Join-Path $verificationDirectory "stdout.txt"
$stderrFile = Join-Path $verificationDirectory "stderr.txt"

$process = Start-Process `
    -FilePath $phpExecutable `
    -ArgumentList @(
        $composerPhar,
        "--version"
    ) `
    -WorkingDirectory $composerRoot `
    -RedirectStandardOutput $stdoutFile `
    -RedirectStandardError $stderrFile `
    -NoNewWindow `
    -Wait `
    -PassThru

$composerExitCode = $process.ExitCode

if ($composerExitCode -ne 0) {
$stderr = ""

if (Test-Path -LiteralPath $stderrFile) {
    $stderr = Get-Content -LiteralPath $stderrFile -Raw
}

throw "Composer version check failed. Exit code: $composerExitCode. $stderr"

}

$stdout = ""

if (Test-Path -LiteralPath $stdoutFile) {
$stdout = Get-Content -LiteralPath $stdoutFile -Raw
}

$stderr = ""

if (Test-Path -LiteralPath $stderrFile) {
$stderr = Get-Content -LiteralPath $stderrFile -Raw
}

$composerVersionOutput = @(
$stdout
$stderr
) | Where-Object {
-not [string]::IsNullOrWhiteSpace($_)
}

$composerVersionText = (
$composerVersionOutput |
ForEach-Object {
$_ -split "`r?`n"
} |
ForEach-Object {
$_.ToString().Trim()
} |
Where-Object {
$_.ToString() -match "^Composer version\s"
} |
Select-Object -First 1
)

if ([string]::IsNullOrWhiteSpace($composerVersionText)) {
throw "Unable to determine Composer version."
}

Write-OK $composerVersionText

Write-Step "Checking Composer PHP runtime"

$composerPhpOutput = (
$composerVersionOutput |
ForEach-Object {
$_ -split "`r?`n"
} |
ForEach-Object {
$_.ToString().Trim()
} |
Where-Object {
$_.ToString() -match "^PHP version\s"
} |
Select-Object -First 1
)

if ([string]::IsNullOrWhiteSpace($composerPhpOutput)) {
throw "Unable to determine PHP runtime used by Composer."
}

Write-OK $composerPhpOutput

Write-Step "Adding Composer to User PATH"

Add-ToPath -Path $composerRoot -Scope User

Write-Step "Adding Composer global vendor/bin to User PATH"

Add-ToPath -Path $composerGlobalBin -Scope User

Write-Step "Configuring Composer cache"

Set-EnvironmentVariableSafe -Name "COMPOSER_CACHE_DIR" -Value $composerCache -Scope User

Write-OK "COMPOSER_CACHE_DIR configured"

Write-Step "Configuring portable Composer global home"

Set-EnvironmentVariableSafe -Name "COMPOSER_HOME" -Value $composerHome -Scope User

Write-OK "COMPOSER_HOME configured"

Write-Step "Setting Composer environment variables"

Set-EnvironmentVariableSafe -Name "COMPOSER_ROOT" -Value $composerRoot -Scope User
Set-EnvironmentVariableSafe -Name "COMPOSER_PHAR" -Value $composerPhar -Scope User

Write-OK "COMPOSER_ROOT configured"
Write-OK "COMPOSER_PHAR configured"

Write-Step "Verifying portable Composer directories"

if (-not (Test-DirectoryExists -Path $composerHome)) {
throw "Composer global home was not created: $composerHome"
}

if (-not (Test-DirectoryExists -Path $composerGlobalBin)) {
throw "Composer global bin directory was not created: $composerGlobalBin"
}

if (-not (Test-DirectoryExists -Path $composerCache)) {
throw "Composer cache directory was not created: $composerCache"
}

Write-OK "Composer global home verified"
Write-OK "Composer global bin verified"
Write-OK "Composer cache verified"

Write-Step "Verifying Composer global configuration"

$globalHomeOutput = & $phpExecutable $composerPhar config --global home 2>&1

if ($LASTEXITCODE -ne 0) {
throw "Unable to read Composer global home. Output: $globalHomeOutput"
}

$globalHome = (
$globalHomeOutput |
Select-Object -Last 1
).ToString().Trim()

if ([string]::IsNullOrWhiteSpace($globalHome)) {
throw "Composer returned an empty global home path."
}

$expectedGlobalHome = [System.IO.Path]::GetFullPath($composerHome)
$actualGlobalHome = [System.IO.Path]::GetFullPath($globalHome)

if ($actualGlobalHome -ne $expectedGlobalHome) {
throw "Composer global home verification failed. Expected '$expectedGlobalHome' but got '$actualGlobalHome'."
}

Write-OK "Composer global home: $actualGlobalHome"

$expectedGlobalBin = [System.IO.Path]::GetFullPath($composerGlobalBin)

if (-not (Test-Path -LiteralPath $expectedGlobalBin -PathType Container)) {
    throw "Composer global bin directory does not exist: $expectedGlobalBin"
}

Write-OK "Composer global bin: $expectedGlobalBin"

Write-Step "Verifying Composer configuration"

Write-OK "Composer PATH configured"
Write-OK "Composer global vendor/bin PATH configured"
Write-OK "COMPOSER_ROOT configured"
Write-OK "COMPOSER_PHAR configured"
Write-OK "COMPOSER_CACHE_DIR configured"
Write-OK "COMPOSER_HOME configured"

if (Test-Path -LiteralPath $verificationDirectory) {
Remove-Item -LiteralPath $verificationDirectory -Recurse -Force
}

Write-Host ""
Write-Host "Portable Composer configuration completed." -ForegroundColor Green
Write-Host "Version     : $composerVersionText" -ForegroundColor Green
Write-Host "Location    : $composerRoot" -ForegroundColor Green
Write-Host "Cache       : $composerCache" -ForegroundColor Green
Write-Host "Global Home : $composerHome" -ForegroundColor Green
Write-Host "Global Bin  : $composerGlobalBin" -ForegroundColor Green
