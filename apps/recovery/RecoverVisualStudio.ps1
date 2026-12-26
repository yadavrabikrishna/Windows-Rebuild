
#Requires -Version 5.1

[CmdletBinding()]
param(
    [ValidateSet('Inspect', 'Validate')]
    [string]$Mode = 'Inspect'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Resolve the rebuild root from this script's location.
$RebuildRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$InstallPath = 'D:\Apps\VisualStudio\Community2026'
$ConfigFile = Join-Path $RebuildRoot 'config\visual-studio.vsconfig'
$Bootstrapper = 'D:\Packages\VisualStudio\Bootstrapper\vs_community.exe'
$WindowsKitsFallback = 'D:\Windows Kits\10'

$InstallerRoot = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer'
$SetupExe = Join-Path $InstallerRoot 'setup.exe'
$VsWhere = Join-Path $InstallerRoot 'vswhere.exe'

$IdePath = Join-Path $InstallPath 'Common7\IDE\devenv.exe'
$VcVarsPath = Join-Path $InstallPath 'VC\Auxiliary\Build\vcvars64.bat'
$MsvcRoot = Join-Path $InstallPath 'VC\Tools\MSVC'

$DesktopPath = Join-Path $env:USERPROFILE 'Desktop'
$UserStartMenu = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$CommonStartMenu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'

Write-Host ''
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host ' Visual Studio Recovery Assessment' -ForegroundColor Cyan
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host "Mode          : $Mode"
Write-Host "Rebuild root  : $RebuildRoot"
Write-Host "Install path  : $InstallPath"
Write-Host "Installer path: $InstallerRoot"
Write-Host ''
Write-Host 'This script is read-only. It does not install, repair,'
Write-Host 'register, modify workloads, or create shortcuts.'
Write-Host ''

# ------------------------------------------------------------
# 1. Check persistent files on D:
# ------------------------------------------------------------

Write-Host '=== 1. Persistent Installation Files ===' -ForegroundColor Cyan

$FileChecks = @(
    [PSCustomObject]@{
        Name = 'Visual Studio installation directory'
        Path = $InstallPath
        Type = 'Directory'
    }
    [PSCustomObject]@{
        Name = 'Visual Studio IDE'
        Path = $IdePath
        Type = 'File'
    }
    [PSCustomObject]@{
        Name = 'MSVC environment setup'
        Path = $VcVarsPath
        Type = 'File'
    }
    [PSCustomObject]@{
        Name = 'MSVC compiler directory'
        Path = $MsvcRoot
        Type = 'Directory'
    }
    [PSCustomObject]@{
        Name = 'Saved workload configuration'
        Path = $ConfigFile
        Type = 'File'
    }
    [PSCustomObject]@{
        Name = 'Visual Studio bootstrapper'
        Path = $Bootstrapper
        Type = 'File'
    }
)

$FileResults = foreach ($Check in $FileChecks) {
    $Exists = if ($Check.Type -eq 'Directory') {
        Test-Path -LiteralPath $Check.Path -PathType Container
    }
    else {
        Test-Path -LiteralPath $Check.Path -PathType Leaf
    }

    [PSCustomObject]@{
        Check  = $Check.Name
        Exists = $Exists
        Path   = $Check.Path
    }
}

$FileResults | Format-Table Check, Exists, Path -AutoSize -Wrap

$IdeExists = Test-Path -LiteralPath $IdePath -PathType Leaf
$VcVarsExists = Test-Path -LiteralPath $VcVarsPath -PathType Leaf
$MsvcRootExists = Test-Path -LiteralPath $MsvcRoot -PathType Container

# ------------------------------------------------------------
# 2. Check Visual Studio installer utilities
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 2. Windows Installer Utilities ===' -ForegroundColor Cyan

$SetupExists = Test-Path -LiteralPath $SetupExe -PathType Leaf
$VsWhereExists = Test-Path -LiteralPath $VsWhere -PathType Leaf

[PSCustomObject]@(
    [PSCustomObject]@{
        Utility = 'Visual Studio setup.exe'
        Exists  = $SetupExists
        Path    = $SetupExe
    }
    [PSCustomObject]@{
        Utility = 'vswhere.exe'
        Exists  = $VsWhereExists
        Path    = $VsWhere
    }
) | Format-Table Utility, Exists, Path -AutoSize -Wrap

# ------------------------------------------------------------
# 3. Validate the saved .vsconfig
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 3. Saved Workload Configuration ===' -ForegroundColor Cyan

$ConfigValid = $false
$ConfigComponentCount = 0
$ConfigError = $null

if (Test-Path -LiteralPath $ConfigFile -PathType Leaf) {
    try {
        $Config = Get-Content -LiteralPath $ConfigFile -Raw |
            ConvertFrom-Json -ErrorAction Stop

        $ConfigComponentCount = @($Config.components).Count

        $ConfigValid = (
            $null -ne $Config.version -and
            $ConfigComponentCount -gt 0
        )

        if (-not $ConfigValid) {
            $ConfigError = 'Missing version or components in the configuration.'
        }
    }
    catch {
        $ConfigError = $_.Exception.Message
    }
}
else {
    $ConfigError = 'The configuration file is missing.'
}

Write-Host "Configuration valid : $ConfigValid"
Write-Host "Configured components: $ConfigComponentCount"

if ($ConfigError) {
    Write-Warning "Configuration issue: $ConfigError"
}

# ------------------------------------------------------------
# 4. Discover the MSVC compiler
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 4. MSVC Compiler ===' -ForegroundColor Cyan

$CompilerPath = $null

if ($MsvcRootExists) {
    $Compiler = Get-ChildItem -LiteralPath $MsvcRoot -Directory |
        Sort-Object Name -Descending |
        ForEach-Object {
            $Candidate = Join-Path $_.FullName 'bin\Hostx64\x64\cl.exe'

            if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
                Get-Item -LiteralPath $Candidate
            }
        } |
        Select-Object -First 1

    if ($Compiler) {
        $CompilerPath = $Compiler.FullName
    }
}

$CompilerExists = -not [string]::IsNullOrWhiteSpace($CompilerPath)

Write-Host "MSVC x64 compiler found: $CompilerExists"

if ($CompilerExists) {
    Write-Host "Compiler: $CompilerPath"
}

# ------------------------------------------------------------
# 5. Discover the Windows SDK
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 5. Windows SDK ===' -ForegroundColor Cyan

$SdkRoots = @()

$SdkRegistryPaths = @(
    'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots'
)

foreach ($RegistryPath in $SdkRegistryPaths) {
    try {
        $SdkRegistry = Get-ItemProperty `
            -LiteralPath $RegistryPath `
            -ErrorAction Stop

        if ($SdkRegistry.KitsRoot10) {
            $SdkRoots += [string]$SdkRegistry.KitsRoot10
        }
    }
    catch {
        # A missing registry key is expected on some Windows states.
    }
}

$SdkRoots += @(
    $WindowsKitsFallback,
    'C:\Program Files (x86)\Windows Kits\10'
)

$SdkRoots = @(
    $SdkRoots |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.TrimEnd('\') } |
        Select-Object -Unique
)

$SdkRoot = $null
$SdkVersion = $null

foreach ($CandidateRoot in $SdkRoots) {
    $IncludeRoot = Join-Path $CandidateRoot 'Include'

    if (-not (Test-Path -LiteralPath $IncludeRoot -PathType Container)) {
        continue
    }

    $VersionDirectory = Get-ChildItem -LiteralPath $IncludeRoot -Directory |
        Sort-Object Name -Descending |
        Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'um\Windows.h') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'shared') -PathType Container) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'ucrt') -PathType Container)
        } |
        Select-Object -First 1

    if ($VersionDirectory) {
        $SdkRoot = $CandidateRoot
        $SdkVersion = $VersionDirectory.Name
        break
    }
}

$SdkExists = -not [string]::IsNullOrWhiteSpace($SdkVersion)

Write-Host "Windows SDK found: $SdkExists"

if ($SdkExists) {
    Write-Host "SDK root   : $SdkRoot"
    Write-Host "SDK version: $SdkVersion"
}

# ------------------------------------------------------------
# 6. Check Visual Studio registration through vswhere
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 6. Visual Studio Registration ===' -ForegroundColor Cyan

$MatchingInstance = $null
$RegistrationQuerySucceeded = $false
$RegistrationError = $null

if ($VsWhereExists) {
    try {
        $InstancesOutput = @(
            & $VsWhere -all -products '*' -format json -utf8 2>$null
        )

        $VsWhereExitCode = $LASTEXITCODE

        if ($VsWhereExitCode -eq 0) {
            $RegistrationQuerySucceeded = $true

            $JsonText = $InstancesOutput -join [Environment]::NewLine

            if (-not [string]::IsNullOrWhiteSpace($JsonText)) {
                $Instances = @(
                    ConvertFrom-Json -InputObject $JsonText -ErrorAction Stop
                )

                $MatchingInstance = $Instances |
                    Where-Object {
                        $_.installationPath -and
                        $_.installationPath.TrimEnd('\') -ieq
                            $InstallPath.TrimEnd('\')
                    } |
                    Select-Object -First 1
            }
        }
        else {
            $RegistrationError = "vswhere returned exit code $VsWhereExitCode."
        }
    }
    catch {
        $RegistrationError = $_.Exception.Message
    }
}
else {
    $RegistrationError = 'vswhere.exe is missing; registration cannot be verified.'
}

$Registered = $null -ne $MatchingInstance
$Complete = $Registered -and $MatchingInstance.isComplete -eq $true
$Launchable = $Registered -and $MatchingInstance.isLaunchable -eq $true

Write-Host "Registration query succeeded: $RegistrationQuerySucceeded"
Write-Host "Expected instance registered : $Registered"
Write-Host "Installation complete        : $Complete"
Write-Host "Installation launchable      : $Launchable"

if ($Registered) {
    $MatchingInstance |
        Select-Object displayName, installationVersion, installationPath,
            instanceId, isComplete, isLaunchable, isRebootRequired |
        Format-List
}
elseif ($RegistrationError) {
    Write-Warning $RegistrationError
}
else {
    Write-Warning 'The expected D: installation was not found in vswhere results.'
}

# ------------------------------------------------------------
# 7. Check shortcuts without changing them
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 7. Start Menu and Desktop Shortcuts ===' -ForegroundColor Cyan

$ShortcutResults = @()
$ShortcutSearchRoots = @(
    $DesktopPath,
    $UserStartMenu,
    $CommonStartMenu
) |
    Select-Object -Unique

$Shell = $null

try {
    $Shell = New-Object -ComObject WScript.Shell

    foreach ($Root in $ShortcutSearchRoots) {
        if (-not (Test-Path -LiteralPath $Root -PathType Container)) {
            continue
        }

        $Shortcuts = Get-ChildItem -LiteralPath $Root -Filter '*.lnk' -File -Recurse `
            -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^Visual Studio(\s|\.|$)' }

        foreach ($ShortcutFile in $Shortcuts) {
            try {
                $Shortcut = $Shell.CreateShortcut($ShortcutFile.FullName)
                $Target = [string]$Shortcut.TargetPath

                $ShortcutResults += [PSCustomObject]@{
                    Shortcut   = $ShortcutFile.FullName
                    Target     = $Target
                    TargetExists = (
                        -not [string]::IsNullOrWhiteSpace($Target) -and
                        (Test-Path -LiteralPath $Target -PathType Leaf)
                    )
                }
            }
            catch {
                $ShortcutResults += [PSCustomObject]@{
                    Shortcut   = $ShortcutFile.FullName
                    Target     = '(unable to read shortcut)'
                    TargetExists = $false
                }
            }
        }
    }
}
catch {
    Write-Warning "Shortcut inspection was unavailable: $($_.Exception.Message)"
}

if ($ShortcutResults.Count -gt 0) {
    $ShortcutResults |
        Format-Table Shortcut, TargetExists, Target -AutoSize -Wrap
}
else {
    Write-Host 'No matching Visual Studio shortcuts were found.'
}

$ExpectedVsShortcut = $ShortcutResults |
    Where-Object {
        $_.Target -and
        $_.Target.TrimEnd('\') -ieq $IdePath.TrimEnd('\') -and
        $_.TargetExists
    } |
    Select-Object -First 1

$VisualStudioShortcutValid = $null -ne $ExpectedVsShortcut

Write-Host "Valid shortcut to expected IDE: $VisualStudioShortcutValid"

# ------------------------------------------------------------
# 8. Assessment
# ------------------------------------------------------------

Write-Host ''
Write-Host '=== 8. Recovery Assessment ===' -ForegroundColor Cyan

$FilesHealthy = (
    $IdeExists -and
    $VcVarsExists -and
    $CompilerExists -and
    $SdkExists -and
    $ConfigValid
)

$RegistrationHealthy = (
    $RegistrationQuerySucceeded -and
    $Registered -and
    $Complete -and
    $Launchable
)

$Healthy = $FilesHealthy -and $RegistrationHealthy

if ($Healthy) {
    Write-Host 'STATUS: HealthyRegisteredInstallation' -ForegroundColor Green
    Write-Host 'Visual Studio registration and required toolchain checks passed.'

    if (-not $VisualStudioShortcutValid) {
        Write-Warning 'The IDE is healthy, but a valid shortcut to the expected IDE was not found.'
    }
}
elseif ($FilesHealthy -and -not $RegistrationHealthy) {
    Write-Warning 'STATUS: FilesPresentRegistrationIncomplete'
    Write-Host 'The D: toolchain appears present, but Windows registration is missing or unverified.'
    Write-Host 'Do not assume the bootstrapper can register the surviving installation without changes.'
}
elseif (-not $IdeExists) {
    Write-Warning 'STATUS: IDEFilesMissing'
    Write-Host 'The expected IDE executable is missing.'
}
else {
    Write-Warning 'STATUS: ToolchainValidationIncomplete'
    Write-Host 'One or more required toolchain, SDK, or configuration checks failed.'
}

Write-Host ''
Write-Host '=== Recovery Evidence Summary ===' -ForegroundColor Cyan

[PSCustomObject]@{
    PersistentFilesHealthy = $FilesHealthy
    RegistrationHealthy   = $RegistrationHealthy
    InstallerSetupExists  = $SetupExists
    VsWhereExists         = $VsWhereExists
    BootstrapperExists    = Test-Path -LiteralPath $Bootstrapper -PathType Leaf
    ConfigValid           = $ConfigValid
    CompilerExists        = $CompilerExists
    WindowsSdkExists      = $SdkExists
    IdeShortcutValid      = $VisualStudioShortcutValid
    OverallHealthy        = $Healthy
} | Format-List

Write-Host 'No installation files, registry settings, or shortcuts were changed.'

if ($Mode -eq 'Validate' -and -not $Healthy) {
    throw 'Visual Studio validation failed. Review the recovery assessment above.'
}

if ($Mode -eq 'Validate') {
    Write-Host 'Visual Studio validation passed.' -ForegroundColor Green
}
