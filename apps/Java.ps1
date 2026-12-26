#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring Oracle JDK 21 as the default"

$config = Get-EnvironmentConfig
$javaRoot = [string]$config.applications.java
$javaBin = Join-Path $javaRoot "bin"
$javaExe = Join-Path $javaBin "java.exe"
$javacExe = Join-Path $javaBin "javac.exe"

if ([string]::IsNullOrWhiteSpace($javaRoot)) {
    throw "Java installation path is missing from environment.json."
}

if ($javaRoot.TrimEnd('\') -ine "D:\Apps\Portable\Java\jdk-21") {
    throw "Expected JDK 21 as configured default. Found: $javaRoot"
}

foreach ($exe in @($javaExe, $javacExe)) {
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw "Required Java executable was not found: $exe"
    }
}

# Back up the previous JAVA_HOME before changing it.
$currentJavaHome = [Environment]::GetEnvironmentVariable("JAVA_HOME", "User")

if ($currentJavaHome -ine $javaRoot) {
    $backupDirectory = "D:\Backup\Windows-Rebuild-State\backups\Environment"
    Ensure-Directory -Path $backupDirectory

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupFile = Join-Path $backupDirectory "JAVA_HOME-User-$timestamp.txt"

    if ([string]::IsNullOrWhiteSpace($currentJavaHome)) {
        $backupValue = "<not set>"
    }
    else {
        $backupValue = $currentJavaHome
    }

    Set-Content -LiteralPath $backupFile -Value $backupValue -Encoding UTF8
    Write-Host "Previous JAVA_HOME backed up: $backupFile"
}

# Persist JDK 21 as JAVA_HOME.
Set-EnvironmentVariableSafe "JAVA_HOME" $javaRoot

# Put JDK 21 first in persistent User PATH.
# Keep all unrelated entries and retain JDK 27 if it is already present.
$entries = @(Get-PathEntries -Scope User)
$remainingEntries = @(
    $entries | Where-Object {
        (Normalize-PathEntry -Path ([string]$_)).TrimEnd('\') -ine
        (Normalize-PathEntry -Path $javaBin).TrimEnd('\')
    }
)

$newEntries = @($javaBin) + $remainingEntries
$newUserPath = $newEntries -join ';'
$currentUserPath = [Environment]::GetEnvironmentVariable("Path", "User")

if ($newUserPath -ine $currentUserPath) {
    $pathBackup = Backup-Path -Scope User

    [Environment]::SetEnvironmentVariable(
        "Path",
        $newUserPath,
        [EnvironmentVariableTarget]::User
    )

    Write-Host "Previous User PATH backed up: $pathBackup"
}

# Verify persistent User PATH ordering.
$verifiedUserEntries = @(
    [Environment]::GetEnvironmentVariable("Path", "User") -split ';' |
    Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)

if ($verifiedUserEntries.Count -eq 0) {
    throw "Persistent User PATH is unexpectedly empty."
}

$firstUserEntry = (Normalize-PathEntry -Path $verifiedUserEntries[0]).TrimEnd('\')
$expectedJavaBin = (Normalize-PathEntry -Path $javaBin).TrimEnd('\')

if ($firstUserEntry -ine $expectedJavaBin) {
    throw "JDK 21 is not first in persistent User PATH."
}

# Update current PowerShell process PATH so this run uses JDK 21 too.
$processEntries = @(
    $env:Path -split ';' |
    Where-Object {
        -not [string]::IsNullOrWhiteSpace($_) -and
        (Normalize-PathEntry -Path ([string]$_)).TrimEnd('\') -ine $expectedJavaBin
    }
)

$env:JAVA_HOME = $javaRoot
$env:Path = (@($javaBin) + $processEntries) -join ';'

# Verify persistent JAVA_HOME.
$persistedJavaHome = [Environment]::GetEnvironmentVariable("JAVA_HOME", "User")

if ($persistedJavaHome -ine $javaRoot) {
    throw "Persistent JAVA_HOME verification failed: $persistedJavaHome"
}

# Verify Java 21 runtime. Java writes version information to stderr.
$previousErrorActionPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = "Continue"
    $javaOutput = (& $javaExe -version 2>&1 | ForEach-Object { "$_" }) -join [Environment]::NewLine
    $javaOutput = $javaOutput.Trim()
    $javaExitCode = $LASTEXITCODE
}
finally {
    $ErrorActionPreference = $previousErrorActionPreference
}

if ($javaExitCode -ne 0) {
    throw "java -version failed: $javaOutput"
}

if ($javaOutput -notmatch '(?m)java version "21(?:\.|")|^java 21(?:\.|\s|$)') {
    throw "Expected Oracle Java 21; received: $javaOutput"
}

# Verify Java 21 compiler.
$previousErrorActionPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = "Continue"
    $javacOutput = (& $javacExe -version 2>&1 | ForEach-Object { "$_" }) -join [Environment]::NewLine
    $javacOutput = $javacOutput.Trim()
    $javacExitCode = $LASTEXITCODE
}
finally {
    $ErrorActionPreference = $previousErrorActionPreference
}

if ($javacExitCode -ne 0) {
    throw "javac -version failed: $javacOutput"
}

if ($javacOutput -notmatch '(?m)^javac 21(?:\.|\s|$)') {
    throw "Expected javac 21; received: $javacOutput"
}

Write-Host ""
Write-Host "JAVA_HOME : $persistedJavaHome"
Write-Host "Java      : $javaOutput"
Write-Host "Compiler  : $javacOutput"
Write-OK "Oracle JDK 21 configured as the default and verified"