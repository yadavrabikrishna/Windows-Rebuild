#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Validating Visual Studio C++ development toolchain"

$VSRoot = "D:\Apps\VisualStudio\Community2026"
$VSExe = Join-Path $VSRoot "Common7\IDE\devenv.exe"
$VCVars = Join-Path $VSRoot "VC\Auxiliary\Build\vcvars64.bat"
$MSVCRoot = Join-Path $VSRoot "VC\Tools\MSVC"
$VsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$Flutter = Join-Path ([string](Get-EnvironmentConfig).roots.sdk) "flutter\bin\flutter.bat"

$Failures = New-Object System.Collections.Generic.List[string]

# Visual Studio IDE
if (Test-FileExists $VSExe) {
    $Version = (Get-Item -LiteralPath $VSExe).VersionInfo.ProductVersion
    Write-OK "Visual Studio IDE found: $Version"
    Write-Host "  $VSExe"
}
else {
    $Failures.Add("Visual Studio IDE not found: $VSExe")
    Write-Fail "Visual Studio IDE is missing."
}

# MSVC environment setup
if (Test-FileExists $VCVars) {
    Write-OK "MSVC environment script found."
}
else {
    $Failures.Add("MSVC environment script not found: $VCVars")
    Write-Fail "MSVC environment script is missing."
}

# Compiler toolset
$Compiler = $null
if (Test-DirectoryExists $MSVCRoot) {
    $Compiler = Get-ChildItem -LiteralPath $MSVCRoot `
        -Filter cl.exe -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\bin\\Hostx64\\x64\\cl\.exe$' } |
        Select-Object -First 1
}

if ($Compiler) {
    Write-OK "MSVC x64 compiler found."
    Write-Host "  $($Compiler.FullName)"
}
else {
    $Failures.Add("MSVC x64 compiler cl.exe was not found under $MSVCRoot")
    Write-Fail "MSVC x64 compiler is missing."
}

# Visual Studio installation discovery
if (Test-FileExists $VsWhere) {
    $DiscoveredRoot = & $VsWhere -products * -property installationPath 2>$null |
        Where-Object { $_ -eq $VSRoot } |
        Select-Object -First 1

    if ($DiscoveredRoot) {
        Write-OK "vswhere confirms the expected Visual Studio installation."
    }
    else {
        Write-WarnMessage "vswhere did not report the expected installation path."
    }
}
else {
    Write-WarnMessage "vswhere.exe not found at its standard installer path."
}


# Windows SDK — discover registered installations and supported local roots.
$SDKRegistry = Get-ItemProperty `
    -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots" `
    -ErrorAction SilentlyContinue

$SDKRoot = $null
$SDKCandidates = @()

if ($SDKRegistry -and $SDKRegistry.KitsRoot10) {
    $SDKCandidates += [string]$SDKRegistry.KitsRoot10
}

$SDKCandidates += @(
    "D:\Windows Kits\10\",
    "C:\Program Files (x86)\Windows Kits\10\"
)

foreach ($Candidate in ($SDKCandidates | Select-Object -Unique)) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) {
        continue
    }

    $Candidate = $Candidate.TrimEnd('\') + '\'
    $IncludePath = Join-Path $Candidate "Include"
    $LibraryPath = Join-Path $Candidate "Lib"

    if (
        (Test-Path -LiteralPath $IncludePath -PathType Container) -and
        (Test-Path -LiteralPath $LibraryPath -PathType Container)
    ) {
        $SDKRoot = $Candidate
        break
    }
}

if ($SDKRoot) {
    Write-OK "Windows SDK root found: $SDKRoot"
}
else {
    Write-WarnMessage "Windows SDK root not found in registered or configured locations."
}


$SDKInclude = $null
$SDKVersion = $null

if ($SDKRoot) {
    $IncludeRoot = Join-Path $SDKRoot "Include"

    if (Test-DirectoryExists $IncludeRoot) {
        $SDKVersionDirectory = Get-ChildItem -LiteralPath $IncludeRoot `
            -Directory -ErrorAction SilentlyContinue |
            Where-Object {
                (Test-DirectoryExists (Join-Path $_.FullName "um")) -and
                (Test-DirectoryExists (Join-Path $_.FullName "shared")) -and
                (Test-DirectoryExists (Join-Path $_.FullName "ucrt"))
            } |
            Sort-Object Name -Descending |
            Select-Object -First 1

        if ($SDKVersionDirectory) {
            $SDKVersion = $SDKVersionDirectory.Name
            $SDKInclude = $SDKVersionDirectory.FullName
        }
    }
}

if ($SDKVersion) {
    Write-OK "Windows SDK found: $SDKVersion"
    Write-Host "  SDK root: $SDKRoot"
    Write-Host "  Headers:  $SDKInclude"
}
else {
    $Failures.Add("A complete Windows 10/11 SDK was not found in the registered Windows Kits location.")
    Write-Fail "Windows SDK headers (um, shared, ucrt) were not found."
}

# Flutter Windows desktop toolchain check
if (Test-FileExists $Flutter) {
    Write-Host ""
    Write-Step "Checking Flutter Windows desktop support"

    $DoctorOutput = @(& $Flutter doctor -v 2>&1 | ForEach-Object { "$_" })
    $DoctorExitCode = $LASTEXITCODE
    $DoctorOutput | Select-String -Pattern "Visual Studio|Windows SDK|No issues|Unable to locate|Visual Studio is missing|Error"

    $VSDoctorLine = $DoctorOutput |
    Where-Object {
        $_ -match 'Visual Studio\s+-\s+develop Windows apps' -and
        $_ -match 'Visual Studio Community'
    } |
    Select-Object -First 1

    if ($VSDoctorLine) {
        Write-OK "Flutter doctor recognizes the Windows desktop toolchain."
    }
    else {
        Write-WarnMessage "Flutter doctor did not report a successful Visual Studio Windows toolchain check."
        Write-WarnMessage "Review the Flutter doctor output above; optional Flutter checks may also affect its overall exit code."
    }

    if ($DoctorExitCode -ne 0) {
        Write-WarnMessage "flutter doctor returned exit code $DoctorExitCode."
    }
}
else {
    Write-WarnMessage "Flutter executable not found; skipped Flutter toolchain check: $Flutter"
}

Write-Host ""
if ($Failures.Count -gt 0) {
    foreach ($Failure in $Failures) {
        Write-Fail $Failure
        Write-RebuildLog "VisualStudio validation failure: $Failure"
    }

    throw "Visual Studio validation failed with $($Failures.Count) required check(s)."
}

Write-OK "Visual Studio C++ toolchain validation completed."
Write-RebuildLog "Visual Studio C++ toolchain validation completed. IDE version: $Version; MSVC compiler: $($Compiler.FullName); Windows SDK: $SDKVersion."
