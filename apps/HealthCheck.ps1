#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

$script:HealthFailures = 0
$script:HealthWarnings = 0

function Test-Health {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Test)
    try {
        $result = & $Test
        if ($result -is [bool] -and -not $result) { throw "Check returned False." }
        Write-OK $Name
    } catch {
        $script:HealthFailures++
        Write-Host "[FAIL] $Name" -ForegroundColor Red
        Write-Host "       $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Test-HealthWarning {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][scriptblock]$Test)
    try {
        $result = & $Test
        if ($result -is [bool] -and -not $result) { throw "Check returned False." }
        Write-OK $Name
    } catch {
        $script:HealthWarnings++
        Write-WarnMessage "$Name - $($_.Exception.Message)"
    }
}

function Get-PersistentUserValue {
    param([Parameter(Mandatory)][string]$Name)
    $key = Get-ItemProperty -LiteralPath "HKCU:\Environment" -ErrorAction Stop
    $property = $key.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return [string]$property.Value
}

function Normalize-PathForComparison {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return "" }
    $expanded = [Environment]::ExpandEnvironmentVariables($Value.Trim())
    try { $expanded = [System.IO.Path]::GetFullPath($expanded) } catch {}
    return $expanded.TrimEnd('\').ToLowerInvariant()
}

function Test-PersistentPath {
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Expected)
    $actual = Get-PersistentUserValue -Name $Name
    if ([string]::IsNullOrWhiteSpace($actual)) {
        throw "Persistent User environment variable is missing; expected '$Expected'."
    }
    if ((Normalize-PathForComparison $actual) -ne (Normalize-PathForComparison $Expected)) {
        throw "Persistent value is '$actual'; expected '$Expected'."
    }
    return $true
}

function Invoke-ExeAndGetOutput {
    param([Parameter(Mandatory)][string]$Executable, [string[]]$Arguments = @())
    if (-not (Test-Path -LiteralPath $Executable -PathType Leaf)) { throw "Executable does not exist: $Executable" }
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $lines = @(& $Executable @Arguments 2>&1 | ForEach-Object { "$_" })
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $output = ($lines -join [Environment]::NewLine).Trim()
    if ($exitCode -ne 0) { throw "Exit code $exitCode. Output: $output" }
    if ([string]::IsNullOrWhiteSpace($output)) { throw "The command returned no output." }
    return $output
}

function Invoke-CmdAndGetOutput {
    param([Parameter(Mandatory)][string]$CommandFile, [string[]]$Arguments = @())
    if (-not (Test-Path -LiteralPath $CommandFile -PathType Leaf)) { throw "Command wrapper does not exist: $CommandFile" }
    $quotedCommand = '"' + $CommandFile.Replace('"', '""') + '"'
    $quotedArguments = @($Arguments | ForEach-Object { '"' + ([string]$_).Replace('"', '""') + '"' }) -join ' '
    $line = $quotedCommand
    if ($quotedArguments) { $line += " $quotedArguments" }
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $lines = @(& $env:ComSpec /d /s /c $line 2>&1 | ForEach-Object { "$_" })
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $output = ($lines -join [Environment]::NewLine).Trim()
    if ($exitCode -ne 0) { throw "Command wrapper returned exit code $exitCode. Output: $output" }
    if ([string]::IsNullOrWhiteSpace($output)) { throw "Command wrapper returned no output." }
    return $output
}

function Assert-OutputMatches {
    param([Parameter(Mandatory)][string]$Output, [Parameter(Mandatory)][string]$Pattern, [Parameter(Mandatory)][string]$Expected)
    if ($Output -notmatch $Pattern) { throw "Expected $Expected was not detected. Output: $Output" }
    return $true
}

Write-Host ""
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host " Windows-Rebuild Health Check" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "User     : $env:USERNAME"
Write-Host "Profile  : $env:USERPROFILE"
Write-Host "Rebuild  : $RebuildRoot"
Write-Host ""

Write-Step "Execution Policy"
Test-Health "CurrentUser execution policy = RemoteSigned" {
    $policy = Get-ExecutionPolicy -Scope CurrentUser
    if ($policy -ne "RemoteSigned") { throw "CurrentUser policy is '$policy'." }
    return $true
}

Write-Step "Core directories"
$config = Get-EnvironmentConfig
$rootChecks = [ordered]@{
    "Rebuild root" = $config.roots.rebuild
    "Development root" = $config.roots.dev
    "Projects root" = $config.roots.projects
    "Packages root" = $config.roots.packages
    "Data root" = $config.roots.data
    "Apps root" = $config.roots.apps
    "Portable apps root" = $config.roots.portableApps
}
foreach ($item in $rootChecks.GetEnumerator()) {
    $label = [string]$item.Key
    $path = [string]$item.Value
    Test-Health "$label exists: $path" {
        if (-not (Test-Path -LiteralPath $path -PathType Container)) { throw "Directory does not exist." }
        return $true
    }
}

Write-Step "Persistent environment variables"
$expectedEnvironment = [ordered]@{
    DEV_ROOT = [string]$config.roots.dev
    PROJECTS = [string]$config.roots.projects
    DEV_SDK = [string]$config.roots.sdk
    DEV_DATA = [string]$config.roots.data
    DEV_PACKAGES = [string]$config.roots.packages
    DEV_APPS = [string]$config.roots.apps
    DEV_BACKUP = [string]$config.roots.backup
    PIP_CACHE_DIR = (Join-Path ([string]$config.roots.packages) "Python\pip-cache")
}
foreach ($item in $expectedEnvironment.GetEnumerator()) {
    $varName = [string]$item.Key
    $expected = [string]$item.Value
    Test-Health "$varName = $expected" {
        Test-PersistentPath -Name $varName -Expected $expected
    }
}

Write-Step "User PATH"
Test-Health "User PATH parses without empty normalized entries" {
    $entries = @(Get-PathEntries -Scope User)
    foreach ($entry in $entries) {
        if ([string]::IsNullOrWhiteSpace([string]$entry)) { throw "User PATH contains an empty entry." }
    }
    return $true
}

Write-Step "Portable applications"
$applications = @(
    @{
        Name = "Git"; Root = [string]$config.applications.git
        Executable = "cmd\git.exe"; Command = "git"; VersionArgs = @("--version")
        Pattern = "git version\s+\d+\.\d+\.\d+"
    },
    @{
        Name = "VS Code"; Root = [string]$config.applications.vscode
        Executable = "bin\code.cmd"; Command = "code"; VersionArgs = @("--version")
        Pattern = "\d+\.\d+\.\d+"; IsCmd = $true
    },
    @{
        Name = "Node.js"; Root = [string]$config.applications.nodejs
        Executable = "node.exe"; Command = "node"; VersionArgs = @("--version")
        Pattern = "v\d+\.\d+\.\d+"
    },
    @{
        Name = "pnpm"; Root = [string]$config.applications.pnpm
        Executable = "pnpm.exe"; Command = "pnpm"; VersionArgs = @("--version")
        Pattern = "\d+\.\d+\.\d+"
    }
)
foreach ($app in $applications) {
    $appName = [string]$app.Name
    $exe = Join-Path ([string]$app.Root) ([string]$app.Executable)
    Test-Health "$appName executable exists" {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "Missing executable/command wrapper: $exe" }
        return $true
    }
    Test-HealthWarning "$appName command resolves in current process" {
        $resolved = Get-Command ([string]$app.Command) -All -ErrorAction SilentlyContinue
        if ($null -eq $resolved) { throw "Command '$($app.Command)' is not on the current process PATH." }
        return $true
    }
    Test-Health "$appName executable runs" {
        if ($app.ContainsKey("IsCmd") -and $app.IsCmd) {
            $output = Invoke-CmdAndGetOutput -CommandFile $exe -Arguments $app.VersionArgs
        } else {
            $output = Invoke-ExeAndGetOutput -Executable $exe -Arguments $app.VersionArgs
        }
        Assert-OutputMatches -Output $output -Pattern ([string]$app.Pattern) -Expected "$appName version output"
        return $true
    }
}

Write-Step "PHP"
$phpRoot = [Environment]::GetEnvironmentVariable("PHP_ROOT", "User")
if ([string]::IsNullOrWhiteSpace($phpRoot)) { $phpRoot = Join-Path ([string]$config.roots.portableApps) "PHP\php-8.5.11" }
$phpExe = Join-Path $phpRoot "php.exe"
Test-Health "PHP executable exists" {
    if (-not (Test-Path -LiteralPath $phpExe -PathType Leaf)) { throw "Missing: $phpExe" }
    return $true
}
Test-Health "PHP runs" {
    $output = Invoke-ExeAndGetOutput -Executable $phpExe -Arguments @("--version")
    Assert-OutputMatches -Output $output -Pattern "PHP\s+8\.5\.11" -Expected "PHP 8.5.11"
    return $true
}

Write-Step "Microsoft Visual C++ runtime"
foreach ($dll in @("vcruntime140.dll", "vcruntime140_1.dll")) {
    $dllPath = Join-Path $env:WINDIR ("System32\" + $dll)
    Test-Health "$dll exists" {
        if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) { throw "Missing runtime DLL: $dllPath" }
        return $true
    }
}

Write-Step "Composer"
$composerRoot = [Environment]::GetEnvironmentVariable("COMPOSER_ROOT", "User")
if ([string]::IsNullOrWhiteSpace($composerRoot)) { $composerRoot = Join-Path ([string]$config.roots.portableApps) "Composer" }
$composerCmd = Join-Path $composerRoot "composer.cmd"
$composerPhar = Join-Path $composerRoot "composer.phar"
Test-Health "Composer command and PHAR exist" {
    if (-not (Test-Path -LiteralPath $composerCmd -PathType Leaf)) { throw "Missing wrapper: $composerCmd" }
    if (-not (Test-Path -LiteralPath $composerPhar -PathType Leaf)) { throw "Missing PHAR: $composerPhar" }
    return $true
}
Test-Health "Composer runs" {
    $output = Invoke-CmdAndGetOutput -CommandFile $composerCmd -Arguments @("--version")
    Assert-OutputMatches -Output $output -Pattern "Composer version\s+2\.10\.3" -Expected "Composer 2.10.3"
    return $true
}

Write-Step "Python"
$pythonRoot = [Environment]::GetEnvironmentVariable("PYTHON_ROOT", "User")
if ([string]::IsNullOrWhiteSpace($pythonRoot)) { $pythonRoot = Join-Path ([string]$config.roots.portableApps) "Python" }
$pythonExe = Join-Path $pythonRoot "Python315\python.exe"
Test-Health "Python executable exists" {
    if (-not (Test-Path -LiteralPath $pythonExe -PathType Leaf)) { throw "Missing: $pythonExe" }
    return $true
}
Test-Health "Python runs" {
    $output = Invoke-ExeAndGetOutput -Executable $pythonExe -Arguments @("--version")
    Assert-OutputMatches -Output $output -Pattern "Python\s+3\.15\.\d+" -Expected "Python 3.15.x"
    return $true
}
Test-Health "pip runs" {
    $output = Invoke-ExeAndGetOutput -Executable $pythonExe -Arguments @("-m", "pip", "--version")
    Assert-OutputMatches -Output $output -Pattern "pip\s+\d+(\.\d+)+" -Expected "a valid pip version"
    return $true
}
Test-Health "Python venv module is available" {
    $output = Invoke-ExeAndGetOutput -Executable $pythonExe -Arguments @("-c", "import venv; print(venv.__file__)")
    if ([string]::IsNullOrWhiteSpace($output)) { throw "venv import produced no output." }
    return $true
}

Write-Step "Java / Oracle JDK 21 default"

$javaRoot = [string]$config.applications.java
$javaBin = Join-Path $javaRoot "bin"
$javaExe = Join-Path $javaBin "java.exe"
$javacExe = Join-Path $javaBin "javac.exe"

Test-Health "Java 21 installation path is configured" {
    if ($javaRoot.TrimEnd('\') -ine "D:\Apps\Portable\Java\jdk-21") {
        throw "Expected JDK 21 in environment.json; found '$javaRoot'."
    }
    foreach ($exe in @($javaExe, $javacExe)) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "Java executable missing: $exe"
        }
    }
    return $true
}

Test-Health "Persistent JAVA_HOME points to Oracle JDK 21" {
    $actual = [Environment]::GetEnvironmentVariable("JAVA_HOME", "User")
    if ([string]::IsNullOrWhiteSpace($actual)) {
        throw "Persistent User JAVA_HOME is not set."
    }
    if ((Normalize-PathForComparison $actual) -ne
        (Normalize-PathForComparison $javaRoot)) {
        throw "JAVA_HOME mismatch. Expected '$javaRoot'; found '$actual'."
    }
    return $true
}

Test-Health "JDK 21 bin directory is first in persistent User PATH" {
    $entries = @(Get-PathEntries -Scope User)
    if ($entries.Count -eq 0) {
        throw "Persistent User PATH is empty."
    }
    $first = Normalize-PathForComparison ([string]$entries[0])
    $expected = Normalize-PathForComparison $javaBin
    if ($first -ne $expected) {
        throw "JDK 21 bin is not first in User PATH. First entry: $($entries[0])"
    }
    return $true
}

Test-Health "Oracle Java 21 runtime runs" {
    $output = Invoke-ExeAndGetOutput -Executable $javaExe -Arguments @("-version")
    Assert-OutputMatches -Output $output -Pattern 'java version "21(?:\.|")|^java 21(?:\.|\s|$)' -Expected "Oracle Java 21"
    return $true
}

Test-Health "Java 21 compiler runs" {
    $output = Invoke-ExeAndGetOutput -Executable $javacExe -Arguments @("-version")
    Assert-OutputMatches -Output $output -Pattern '^javac 21(?:\.|\s|$)' -Expected "javac 21"
    return $true
}

Test-Health "Oracle JDK 27 remains installed and available" {
    foreach ($exe in @(
        "D:\Apps\Portable\Java\jdk-27\bin\java.exe",
        "D:\Apps\Portable\Java\jdk-27\bin\javac.exe"
    )) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "JDK 27 executable missing: $exe"
        }
    }
    return $true
}

Test-Health "Oracle Java 27 secondary runtime runs" {
    $exe = "D:\Apps\Portable\Java\jdk-27\bin\java.exe"
    $output = Invoke-ExeAndGetOutput -Executable $exe -Arguments @("-version")
    Assert-OutputMatches -Output $output -Pattern 'java version "27"|^java 27' -Expected "Oracle Java 27"
    return $true
}

Test-Health "Java 27 secondary compiler runs" {
    $exe = "D:\Apps\Portable\Java\jdk-27\bin\javac.exe"
    $output = Invoke-ExeAndGetOutput -Executable $exe -Arguments @("-version")
    Assert-OutputMatches -Output $output -Pattern '^javac 27(?:\s|$)' -Expected "javac 27"
    return $true
}
Write-Step "Flutter SDK"

$flutterRoot = Join-Path ([string]$config.roots.sdk) "flutter"
$flutterBin = Join-Path $flutterRoot "bin"
$flutterBat = Join-Path $flutterBin "flutter.bat"
$dartBat = Join-Path $flutterBin "dart.bat"
$flutterPubCache = Join-Path ([string]$config.roots.packages) "Flutter\PubCache"

Test-Health "Flutter and Dart executables exist" {
    foreach ($exe in @($flutterBat, $dartBat)) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "Missing: $exe"
        }
    }
    return $true
}

Test-Health "Flutter bin directory exists in persistent User PATH" {
    $entries = @(Get-PathEntries -Scope User)
    $expected = Normalize-PathForComparison $flutterBin
    $found = @($entries | Where-Object {
        (Normalize-PathForComparison ([string]$_)) -eq $expected
    })

    if ($found.Count -eq 0) {
        throw "Flutter bin directory is not in persistent User PATH: $flutterBin"
    }
    return $true
}

Test-Health "Persistent PUB_CACHE points to D: package storage" {
    Test-PersistentPath -Name "PUB_CACHE" -Expected $flutterPubCache
}

Test-Health "Flutter Pub cache directory exists" {
    if (-not (Test-Path -LiteralPath $flutterPubCache -PathType Container)) {
        throw "Missing Flutter Pub cache directory: $flutterPubCache"
    }
    return $true
}

Test-Health "Flutter command runs" {
    $output = @(& $flutterBat --version 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "Flutter exited with code $exitCode. $output"
    }
    Assert-OutputMatches -Output $output -Pattern 'Flutter\s+\d+\.\d+\.\d+' -Expected "a valid Flutter version"
    return $true
}

Test-Health "Dart command runs" {
    $output = @(& $dartBat --version 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "Dart exited with code $exitCode. $output"
    }
    Assert-OutputMatches -Output $output -Pattern 'Dart SDK version:\s*\d+\.\d+\.\d+' -Expected "a valid Dart SDK version"
    return $true
}

Write-Step "Android development tools"

$androidSdk = "D:\Apps\SDK\Android"
$androidStudio = "D:\Apps\Android Studio\bin\studio64.exe"
$androidAdb = Join-Path $androidSdk "platform-tools\adb.exe"
$androidEmulator = Join-Path $androidSdk "emulator\emulator.exe"
$androidSdkManager = Join-Path $androidSdk "cmdline-tools\latest\bin\sdkmanager.bat"
$androidAvdManager = Join-Path $androidSdk "cmdline-tools\latest\bin\avdmanager.bat"
$androidAvdHome = "D:\Data\Android\avd"

Test-Health "Android Studio executable exists" {
    if (-not (Test-Path -LiteralPath $androidStudio -PathType Leaf)) {
        throw "Missing: $androidStudio"
    }
    return $true
}

Test-Health "Android SDK platform-tools and ADB exist" {
    if (-not (Test-Path -LiteralPath $androidAdb -PathType Leaf)) {
        throw "Missing: $androidAdb"
    }
    return $true
}

Test-Health "Android emulator tool exists" {
    if (-not (Test-Path -LiteralPath $androidEmulator -PathType Leaf)) {
        throw "Missing: $androidEmulator"
    }
    return $true
}

Test-Health "Android SDK manager exists" {
    if (-not (Test-Path -LiteralPath $androidSdkManager -PathType Leaf)) {
        throw "Missing: $androidSdkManager"
    }
    return $true
}

Test-Health "Android AVD manager exists" {
    if (-not (Test-Path -LiteralPath $androidAvdManager -PathType Leaf)) {
        throw "Missing: $androidAvdManager"
    }
    return $true
}

Test-Health "Persistent ANDROID_HOME points to the SDK" {
    Test-PersistentPath -Name "ANDROID_HOME" -Expected $androidSdk
}

Test-Health "Persistent ANDROID_SDK_ROOT points to the SDK" {
    Test-PersistentPath -Name "ANDROID_SDK_ROOT" -Expected $androidSdk
}

Test-Health "Persistent ANDROID_AVD_HOME points to the D: AVD directory" {
    Test-PersistentPath -Name "ANDROID_AVD_HOME" -Expected $androidAvdHome
}

Test-Health "Android AVD data directory exists" {
    if (-not (Test-Path -LiteralPath $androidAvdHome -PathType Container)) {
        throw "Missing AVD directory: $androidAvdHome"
    }
    return $true
}

Test-Health "Android emulator can enumerate available AVDs" {
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        $avdOutput = @(& $androidEmulator -list-avds 2>&1 | ForEach-Object { "$_" })
        $avdExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }

    if ($avdExitCode -ne 0) {
        throw "emulator -list-avds failed (exit $avdExitCode): $($avdOutput -join '; ')"
    }

    $availableAvds = @($avdOutput | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($availableAvds.Count -gt 0) {
        Write-Host ("       Available AVDs: " + ($availableAvds -join ", ")) -ForegroundColor DarkGray
    }
    else {
        Write-Host "       No AVDs currently registered; physical-device testing remains supported." -ForegroundColor DarkGray
    }
    return $true
}

Test-Health "ADB can enumerate connected devices" {
    $output = Invoke-ExeAndGetOutput -Executable $androidAdb -Arguments @("devices")
    Write-Host ("       " + (($output -split "`r?`n" | Select-Object -Skip 1) -join "; ")) -ForegroundColor DarkGray
    return $true
}

Test-Health "Microsoft JDK 17 runtime and compiler exist" {
    foreach ($exe in @(
        "D:\Apps\Portable\Java\jdk-17\bin\java.exe",
        "D:\Apps\Portable\Java\jdk-17\bin\javac.exe"
    )) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "Missing: $exe"
        }
    }
    return $true
}

Test-Health "Oracle JDK 21 remains the configured default" {
    $expectedJava = [string]$config.applications.java
    Test-PersistentPath -Name "JAVA_HOME" -Expected $expectedJava
}
Write-Step "Expo global cache"

$expoSource = Join-Path $env:USERPROFILE ".expo"
$expoTarget = "D:\Data\Expo"

Test-Health "Expo global data directory exists on D:" {
    if (-not (Test-Path -LiteralPath $expoTarget -PathType Container)) {
        throw "Missing Expo data directory: $expoTarget"
    }
    return $true
}

Test-Health "User Expo directory is a junction to D:\Data\Expo" {
    if (-not (Test-Path -LiteralPath $expoSource)) {
        throw "Missing user Expo path: $expoSource"
    }

    $expoItem = Get-Item -LiteralPath $expoSource -Force
    if ($expoItem.LinkType -ne "Junction") {
        throw "Expected a junction at $expoSource; found attributes: $($expoItem.Attributes)"
    }

    $actualTarget = [string](@($expoItem.Target)[0])
    if (-not [string]::Equals(
        $actualTarget.TrimEnd('\'),
        $expoTarget.TrimEnd('\'),
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        throw "Expo junction target is '$actualTarget', expected '$expoTarget'."
    }
    return $true
}

Write-Step "Windows virtualization features"

$windowsIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$windowsPrincipal = New-Object Security.Principal.WindowsPrincipal($windowsIdentity)
$isAdministrator = $windowsPrincipal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

Test-HealthWarning "Windows Hypervisor Platform state" {
    if (-not $isAdministrator) {
        throw "Cannot reliably query optional-feature state without an elevated PowerShell session. Run HealthCheck as Administrator to verify it."
    }

    $feature = Get-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -ErrorAction Stop
    Write-Host "       HypervisorPlatform state: $($feature.State)" -ForegroundColor DarkGray

    if ([string]$feature.State -ne "Enabled") {
        throw "HypervisorPlatform is '$($feature.State)'; run the WindowsFeatures component from elevated PowerShell if you want it enabled."
    }
    return $true
}
Write-Step "MySQL command-line tools and service"

$mysqlRoot = "D:\Apps\Database\MySQL\MySQL Server 9.7"
$mysqlBin = Join-Path $mysqlRoot "bin"
$mysqlExe = Join-Path $mysqlBin "mysql.exe"
$mysqldExe = Join-Path $mysqlBin "mysqld.exe"
$mysqlAdminExe = Join-Path $mysqlBin "mysqladmin.exe"
$mysqldumpExe = Join-Path $mysqlBin "mysqldump.exe"
$mysqlConfig = "D:\Data\Databases\MySQL\MySQL Server 9.7\my.ini"
$mysqlData = "D:\Data\Databases\MySQL\MySQL Server 9.7\Data"

Test-HealthWarning "MySQL client tools exist" {
    foreach ($exe in @($mysqlExe, $mysqldExe, $mysqlAdminExe, $mysqldumpExe)) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "Missing MySQL executable: $exe"
        }
    }
    return $true
}

Test-HealthWarning "MySQL bin directory is in persistent User PATH" {
    $expectedPath = Normalize-PathForComparison $mysqlBin
    $userEntries = @(Get-PathEntries -Scope User)
    $match = @($userEntries | Where-Object {
        (Normalize-PathForComparison ([string]$_)) -eq $expectedPath
    })

    if ($match.Count -eq 0) {
        throw "Add '$mysqlBin' to User PATH by running the MySQL component."
    }
    return $true
}

Test-HealthWarning "MySQL commands resolve in the current process" {
    foreach ($name in @("mysql", "mysqld", "mysqladmin", "mysqldump")) {
        if ($null -eq (Get-Command $name -ErrorAction SilentlyContinue)) {
            throw "Command '$name' is not on the current process PATH. Open a new PowerShell session or run the MySQL component."
        }
    }
    return $true
}

Test-HealthWarning "MySQL client and dump tools run" {
    $clientOutput = Invoke-ExeAndGetOutput -Executable $mysqlExe -Arguments @("--version")
    Assert-OutputMatches -Output $clientOutput -Pattern "Ver\s+9\.7\.2" -Expected "MySQL client 9.7.2"

    $dumpOutput = Invoke-ExeAndGetOutput -Executable $mysqldumpExe -Arguments @("--version")
    Assert-OutputMatches -Output $dumpOutput -Pattern "Ver\s+9\.7\.2" -Expected "mysqldump 9.7.2"
    return $true
}

Test-HealthWarning "MySQL configuration and data directory exist" {
    if (-not (Test-Path -LiteralPath $mysqlConfig -PathType Leaf)) {
        throw "MySQL configuration file is missing: $mysqlConfig"
    }
    if (-not (Test-Path -LiteralPath $mysqlData -PathType Container)) {
        throw "Expected MySQL data directory is missing: $mysqlData"
    }
    return $true
}

Test-HealthWarning "MySQL97 service is running and Automatic" {
    $service = Get-CimInstance Win32_Service -Filter "Name='MySQL97'" -ErrorAction Stop
    if ($null -eq $service) {
        throw "Windows service MySQL97 is not registered."
    }
    if ($service.State -ne "Running") {
        throw "MySQL97 service state is '$($service.State)'."
    }
    if ($service.StartMode -ne "Auto") {
        throw "MySQL97 service start mode is '$($service.StartMode)'."
    }
    return $true
}
Write-Step "PostgreSQL command-line tools and service"

$postgresRoot = "D:\Apps\Database\PostgreSQL\18"
$postgresBin = Join-Path $postgresRoot "bin"
$postgresData = "D:\Data\Databases\PostgreSQL\18\data"
$postgresServiceName = "postgresql-x64-18"

$postgresExe = Join-Path $postgresBin "postgres.exe"
$pgCtlExe = Join-Path $postgresBin "pg_ctl.exe"
$psqlExe = Join-Path $postgresBin "psql.exe"
$pgDumpExe = Join-Path $postgresBin "pg_dump.exe"
$pgRestoreExe = Join-Path $postgresBin "pg_restore.exe"

Test-HealthWarning "PostgreSQL 18 binaries exist" {
    foreach ($exe in @($postgresExe, $pgCtlExe, $psqlExe, $pgDumpExe, $pgRestoreExe)) {
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            throw "Missing PostgreSQL executable: $exe"
        }
    }
    return $true
}

Test-HealthWarning "PostgreSQL bin directory is in persistent User PATH" {
    $expectedPath = Normalize-PathForComparison $postgresBin
    $userEntries = @(Get-PathEntries -Scope User)
    $match = @($userEntries | Where-Object {
        (Normalize-PathForComparison ([string]$_)) -eq $expectedPath
    })

    if ($match.Count -eq 0) {
        throw "Add '$postgresBin' to User PATH by running the PostgreSQL component."
    }
    return $true
}

Test-HealthWarning "PostgreSQL commands resolve in the current process" {
    foreach ($name in @("postgres", "pg_ctl", "psql", "pg_dump", "pg_restore")) {
        $command = Get-Command $name -ErrorAction SilentlyContinue

        if ($null -eq $command) {
            throw "Command '$name' is not on the current process PATH. Open a new PowerShell session or run the PostgreSQL component."
        }

        $expectedExe = Join-Path $postgresBin "$name.exe"
        if ($command.Source -and
            (Normalize-PathForComparison $command.Source) -ne
            (Normalize-PathForComparison $expectedExe)) {
            throw "Command '$name' resolves to '$($command.Source)' instead of '$expectedExe'."
        }
    }
    return $true
}

Test-HealthWarning "PostgreSQL client and backup tools report version 18" {
    $clientOutput = Invoke-ExeAndGetOutput -Executable $psqlExe -Arguments @("--version")
    Assert-OutputMatches -Output $clientOutput -Pattern 'PostgreSQL\)\s+18(?:\.|$)' -Expected "PostgreSQL 18 psql client"

    $dumpOutput = Invoke-ExeAndGetOutput -Executable $pgDumpExe -Arguments @("--version")
    Assert-OutputMatches -Output $dumpOutput -Pattern 'PostgreSQL\)\s+18(?:\.|$)' -Expected "PostgreSQL 18 pg_dump"

    $restoreOutput = Invoke-ExeAndGetOutput -Executable $pgRestoreExe -Arguments @("--version")
    Assert-OutputMatches -Output $restoreOutput -Pattern 'PostgreSQL\)\s+18(?:\.|$)' -Expected "PostgreSQL 18 pg_restore"

    return $true
}

Test-HealthWarning "PostgreSQL configuration and existing data cluster exist" {
    $versionFile = Join-Path $postgresData "PG_VERSION"
    $configFile = Join-Path $postgresData "postgresql.conf"

    if (-not (Test-Path -LiteralPath $postgresData -PathType Container)) {
        throw "PostgreSQL data directory is missing: $postgresData"
    }
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
        throw "PostgreSQL cluster version file is missing: $versionFile"
    }
    if (-not (Test-Path -LiteralPath $configFile -PathType Leaf)) {
        throw "PostgreSQL configuration file is missing: $configFile"
    }

    $clusterVersion = (Get-Content -LiteralPath $versionFile -Raw).Trim()
    if ($clusterVersion -ne "18") {
        throw "Expected PostgreSQL cluster version 18; PG_VERSION contains '$clusterVersion'."
    }

    return $true
}

Test-HealthWarning "PostgreSQL service is running and Automatic" {
    $service = Get-CimInstance Win32_Service `
        -Filter "Name='$postgresServiceName'" `
        -ErrorAction Stop

    if ($null -eq $service) {
        throw "Windows service '$postgresServiceName' is not registered."
    }
    if ($service.State -ne "Running") {
        throw "PostgreSQL service state is '$($service.State)'."
    }
    if ($service.StartMode -ne "Auto") {
        throw "PostgreSQL service start mode is '$($service.StartMode)'."
    }
    if ($service.PathName -notmatch [regex]::Escape($postgresData)) {
        throw "PostgreSQL service command does not reference '$postgresData'."
    }
    if ($service.PathName -notmatch [regex]::Escape($pgCtlExe)) {
        throw "PostgreSQL service command does not reference '$pgCtlExe'."
    }

    return $true
}
Write-Step "MongoDB"

$mongoRoot = "D:\Apps\Database\MongoDB"
$mongoServer = Join-Path $mongoRoot "Server\9.0\bin\mongod.exe"
$mongoShell = Join-Path $mongoRoot "Shell\bin\mongosh.exe"
$mongoConfig = Join-Path $mongoRoot "mongod.cfg"
$mongoData = "D:\Data\Databases\MongoDB\db"
$mongoLog = "D:\Data\Databases\MongoDB\log\mongod.log"

# Installation files and directories
foreach ($path in @(
    $mongoServer,
    $mongoShell,
    $mongoConfig,
    $mongoData,
    (Split-Path -Parent $mongoLog)
)) {
    if (Test-Path -LiteralPath $path) {
        Write-Host "  PASS: $path" -ForegroundColor Green
    }
    else {
        Write-Host "  WARNING: Missing $path" -ForegroundColor Yellow
    }
}

# MongoDB Windows service
$mongoService = Get-CimInstance Win32_Service `
    -Filter "Name='MongoDB'" `
    -ErrorAction SilentlyContinue

if ($null -eq $mongoService) {
    Write-Host "  WARNING: MongoDB service not found" -ForegroundColor Yellow
}
else {
    if ($mongoService.State -eq "Running") {
        Write-Host "  PASS: MongoDB service is running" -ForegroundColor Green
    }
    else {
        Write-Host "  WARNING: MongoDB service state is $($mongoService.State)" `
            -ForegroundColor Yellow
    }

    if ($mongoService.StartMode -eq "Auto") {
        Write-Host "  PASS: MongoDB service startup is Automatic" `
            -ForegroundColor Green
    }
    else {
        Write-Host "  WARNING: MongoDB startup mode is $($mongoService.StartMode)" `
            -ForegroundColor Yellow
    }

    if ($mongoService.StartName -eq "NT AUTHORITY\NetworkService") {
        Write-Host "  PASS: MongoDB runs as NetworkService" -ForegroundColor Green
    }
    else {
        Write-Host "  WARNING: MongoDB service account is $($mongoService.StartName)" `
            -ForegroundColor Yellow
    }

    if (
        $mongoService.PathName -like "*mongod.exe*" -and
        $mongoService.PathName -like "*mongod.cfg*" -and
        $mongoService.PathName -like "*--service*"
    ) {
        Write-Host "  PASS: MongoDB service command references its config" `
            -ForegroundColor Green
    }
    else {
        Write-Host "  WARNING: Review MongoDB service command: $($mongoService.PathName)" `
            -ForegroundColor Yellow
    }
}

# Local connectivity only
if (Test-Path -LiteralPath $mongoShell) {
    try {
        $mongoPing = & $mongoShell `
            --quiet `
            --host 127.0.0.1 `
            --port 27017 `
            --eval "JSON.stringify(db.adminCommand({ping:1}))" 2>&1

        if ($LASTEXITCODE -eq 0 -and ($mongoPing -join "`n") -match '"ok"\s*:\s*1') {
            Write-Host "  PASS: MongoDB localhost ping succeeded" `
                -ForegroundColor Green
        }
        else {
            Write-Host "  WARNING: MongoDB localhost ping failed: $($mongoPing -join ' ')" `
                -ForegroundColor Yellow
        }
    }
    catch {
        Write-Host "  WARNING: MongoDB ping check failed: $($_.Exception.Message)" `
            -ForegroundColor Yellow
    }
}
Write-Step "Username independence"
Test-Health "Current user profile is valid" {
    if (-not (Test-Path -LiteralPath $env:USERPROFILE -PathType Container)) { throw "Invalid USERPROFILE: $env:USERPROFILE" }
    return $true
}
Test-Health "Current APPDATA is valid" {
    if (-not (Test-Path -LiteralPath $env:APPDATA -PathType Container)) { throw "Invalid APPDATA: $env:APPDATA" }
    return $true
}
Test-Health "Current LOCALAPPDATA is valid" {
    if (-not (Test-Path -LiteralPath $env:LOCALAPPDATA -PathType Container)) { throw "Invalid LOCALAPPDATA: $env:LOCALAPPDATA" }
    return $true
}

# Historical backups and logs are excluded. Check absolute profile paths,
# not bare username strings; current user names in documentation are harmless.
$activeFiles = @(
    Get-ChildItem -LiteralPath $RebuildRoot -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object {
        $_.Extension -in @(".ps1", ".json") -and
        $_.FullName -notmatch '(?i)\\backups\\' -and
        $_.FullName -notmatch '(?i)\\logs\\'
    }
)
foreach ($oldUsername in @("rabik", "rabikryadav")) {
    Test-Health "No hard-coded absolute C:\Users\$oldUsername path in active scripts/config" {
        $pattern = '(?i)C:\\Users\\' + [regex]::Escape($oldUsername) + '(?:\\|["''])'
        $found = @()
        foreach ($file in $activeFiles) {
            $hits = Select-String -LiteralPath $file.FullName -Pattern $pattern -AllMatches -ErrorAction SilentlyContinue
            if ($hits) { $found += $hits }
        }
        if ($found.Count -gt 0) {
            $locations = ($found | ForEach-Object { "$($_.Path):$($_.LineNumber)" }) -join "; "
            throw "Found hard-coded absolute user path at $locations"
        }
        return $true
    }
}


# BEGIN Docker health checks
Write-Step "Docker Desktop"

$dockerRoot = 'D:\Apps\Docker\Docker'
$dockerExe = Join-Path $dockerRoot 'Docker Desktop.exe'
$dockerCli = Join-Path $dockerRoot 'resources\bin\docker.exe'
$dockerDataRoot = 'D:\Data\Docker'

Test-Health "Docker Desktop executable exists" {
    if (-not (Test-Path -LiteralPath $dockerExe -PathType Leaf)) {
        throw "Docker Desktop executable missing: $dockerExe"
    }
    return $true
}

Test-Health "Docker CLI executable exists" {
    if (-not (Test-Path -LiteralPath $dockerCli -PathType Leaf)) {
        throw "Docker CLI missing: $dockerCli"
    }
    return $true
}

Test-Health "Docker data directory exists on D:" {
    if (-not (Test-Path -LiteralPath $dockerDataRoot -PathType Container)) {
        throw "Docker data directory missing: $dockerDataRoot"
    }
    return $true
}

Test-Health "Docker virtual disk image exists on D:" {
    $diskImages = @(
        Get-ChildItem -LiteralPath $dockerDataRoot -Filter '*.vhdx' -File -Recurse -ErrorAction SilentlyContinue
    )

    if ($diskImages.Count -eq 0) {
        throw "No VHDX disk image found under $dockerDataRoot"
    }

    Write-Host ("  Found {0} VHDX image(s)." -f $diskImages.Count)
    return $true
}

Test-Health "Docker CLI responds" {
    $output = (& $dockerCli --version 2>&1 | Out-String).Trim()
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0 -or [string]::IsNullOrWhiteSpace($output)) {
        throw "Docker CLI failed with exit code $exitCode. $output"
    }

    Write-Host "  $output"
    return $true
}

Test-HealthWarning "Docker Engine is responding" {
    $serverVersion = (
        & $dockerCli version --format '{{.Server.Version}}' 2>$null |
        Out-String
    ).Trim()
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0 -or [string]::IsNullOrWhiteSpace($serverVersion)) {
        throw 'Docker Engine is unavailable or still starting.'
    }

    Write-Host "  Docker Engine server version: $serverVersion"
    return $true
}
# END Docker health checks
# BEGIN Media tools health checks
Write-Step "Media tools (FFmpeg, EdgeTTS, yt-dlp)"

$ffmpegRoot     = [string]$config.applications.ffmpeg
$edgeTtsRoot    = [string]$config.applications.edgetts
$edgeTtsScripts = Join-Path $edgeTtsRoot "venv\Scripts"
$ytDlpRoot      = [string]$config.applications.ytdlp

$mediaChecks = @(
    @{ Name = "FFmpeg";  PathDir = $ffmpegRoot;     Exe = (Join-Path $ffmpegRoot "ffmpeg.exe");         Command = "ffmpeg" },
    @{ Name = "FFprobe"; PathDir = $ffmpegRoot;     Exe = (Join-Path $ffmpegRoot "ffprobe.exe");        Command = "ffprobe" },
    @{ Name = "EdgeTTS"; PathDir = $edgeTtsScripts; Exe = (Join-Path $edgeTtsScripts "edge-tts.exe");   Command = "edge-tts" },
    @{ Name = "yt-dlp";  PathDir = $ytDlpRoot;      Exe = (Join-Path $ytDlpRoot "yt-dlp.exe");          Command = "yt-dlp" }
)

$userPathNormalized = @(Get-PathEntries -Scope User | ForEach-Object { Normalize-PathForComparison $_ })

foreach ($tool in $mediaChecks) {
    $tName = $tool.Name
    $tExe  = $tool.Exe
    $tDir  = $tool.PathDir
    $tCmd  = $tool.Command

    Test-Health "$tName executable exists" {
        if (-not (Test-Path -LiteralPath $tExe -PathType Leaf)) {
            throw "Missing executable: $tExe"
        }
        return $true
    }

    Test-HealthWarning "$tName directory is in persistent User PATH" {
        $expected = Normalize-PathForComparison $tDir
        if ($userPathNormalized -notcontains $expected) {
            throw "Not in User PATH: $tDir"
        }
        return $true
    }

    Test-HealthWarning "$tName command resolves in current process" {
        if ($null -eq (Get-Command $tCmd -ErrorAction SilentlyContinue)) {
            throw "Command '$tCmd' not found on current process PATH. Open a fresh PowerShell window."
        }
        return $true
    }
}
# END Media tools health checks
Write-Host ""
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host " Health Check Summary" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host "Failures : $script:HealthFailures"
Write-Host "Warnings : $script:HealthWarnings"
Write-Host ""
if ($script:HealthFailures -gt 0) {
    Write-Host "[FAIL] Windows-Rebuild health check failed." -ForegroundColor Red
    throw "Health check failed with $script:HealthFailures failure(s)."
}
if ($script:HealthWarnings -gt 0) {
    Write-Host "[WARN] Health check passed with warnings." -ForegroundColor Yellow
} else {
    Write-Host "[PASS] Windows-Rebuild health check passed." -ForegroundColor Green
}
# BEGIN Blender health checks
Write-Step "Blender"

$blenderRoot = [string]$config.applications.blender
$blenderExe  = Join-Path $blenderRoot "blender.exe"

Test-Health "Blender executable exists" {
    if (-not (Test-Path -LiteralPath $blenderExe -PathType Leaf)) {
        throw "Missing executable: $blenderExe"
    }
    return $true
}

Test-HealthWarning "Blender directory is in persistent User PATH" {
    $expected = Normalize-PathForComparison $blenderRoot
    if ($userPathNormalized -notcontains $expected) {
        throw "Not in User PATH: $blenderRoot"
    }
    return $true
}

Test-HealthWarning "Blender command resolves in current process" {
    if ($null -eq (Get-Command "blender" -ErrorAction SilentlyContinue)) {
        throw "Command 'blender' not found on current process PATH. Open a fresh PowerShell window."
    }
    return $true
}
# END Blender health checks


