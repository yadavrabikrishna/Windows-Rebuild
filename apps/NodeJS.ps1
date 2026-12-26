Set-StrictMode -Version Latest

. "$PSScriptRoot\..\modules\Common.ps1"

Write-Step "Configuring portable Node.js and pnpm"

$config = Get-EnvironmentConfig

$nodeRoot = $config.applications.nodejs
$pnpmRoot = $config.applications.pnpm
$pnpmStore = $config.packageCaches.pnpm

$nodeExecutable = Join-Path $nodeRoot "node.exe"
$npmCommand = Join-Path $nodeRoot "npm.cmd"
$npxCommand = Join-Path $nodeRoot "npx.cmd"
$pnpmExecutable = Join-Path $pnpmRoot "pnpm.exe"

Write-Host "Node.js root : $nodeRoot"
Write-Host "Node.js exe  : $nodeExecutable"
Write-Host "npm command  : $npmCommand"
Write-Host "npx command  : $npxCommand"
Write-Host "pnpm root    : $pnpmRoot"
Write-Host "pnpm exe     : $pnpmExecutable"
Write-Host "pnpm store   : $pnpmStore"

Write-Step "Verifying Node.js installation"

if (-not (Test-Path -LiteralPath $nodeExecutable -PathType Leaf)) {
    throw "Node.js executable not found: $nodeExecutable"
}

if (-not (Test-Path -LiteralPath $npmCommand -PathType Leaf)) {
    throw "npm command not found: $npmCommand"
}

if (-not (Test-Path -LiteralPath $npxCommand -PathType Leaf)) {
    throw "npx command not found: $npxCommand"
}

Write-OK "Node.js executable verified"
Write-OK "npm command verified"
Write-OK "npx command verified"

Write-Step "Verifying pnpm installation"

if (-not (Test-Path -LiteralPath $pnpmExecutable -PathType Leaf)) {
    throw "pnpm executable not found: $pnpmExecutable"
}

Write-OK "pnpm executable verified"

Write-Step "Adding Node.js to User PATH"

Add-ToPath $nodeRoot

Write-Step "Adding pnpm to User PATH"

Add-ToPath $pnpmRoot

Write-Step "Configuring pnpm store"

Ensure-Directory $pnpmStore

& $pnpmExecutable config set store-dir $pnpmStore

if ($LASTEXITCODE -ne 0) {
    throw "Failed to configure pnpm store directory."
}

$configuredStore = (& $pnpmExecutable config get store-dir).Trim()

Write-Host "Configured pnpm store: $configuredStore"

if ($configuredStore -ne $pnpmStore) {
    throw "pnpm store verification failed. Expected '$pnpmStore' but got '$configuredStore'."
}

Write-OK "pnpm store configured"

Write-Step "Checking installed versions"

$nodeVersion = (& $nodeExecutable --version).Trim()
$npmVersion = (& $npmCommand --version).Trim()
$npxVersion = (& $npxCommand --version).Trim()
$pnpmVersion = (& $pnpmExecutable --version).Trim()

if ([string]::IsNullOrWhiteSpace($nodeVersion)) {
    throw "Unable to determine Node.js version."
}

if ([string]::IsNullOrWhiteSpace($npmVersion)) {
    throw "Unable to determine npm version."
}

if ([string]::IsNullOrWhiteSpace($npxVersion)) {
    throw "Unable to determine npx version."
}

if ([string]::IsNullOrWhiteSpace($pnpmVersion)) {
    throw "Unable to determine pnpm version."
}

Write-OK "Node.js version: $nodeVersion"
Write-OK "npm version: $npmVersion"
Write-OK "npx version: $npxVersion"
Write-OK "pnpm version: $pnpmVersion"

Write-Step "Setting Node.js environment variables"

Set-EnvironmentVariableSafe "NODE_ROOT" $nodeRoot
Set-EnvironmentVariableSafe "PNPM_ROOT" $pnpmRoot
Set-EnvironmentVariableSafe "PNPM_STORE" $pnpmStore

Write-Step "Configuring persistent npm and npx PowerShell commands"

$profilePath = $PROFILE.CurrentUserAllHosts
$profileDirectory = Split-Path -Parent $profilePath

if (-not (Test-Path -LiteralPath $profileDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $profileDirectory -Force |
        Out-Null
}

if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
    $profileContent = Get-Content -LiteralPath $profilePath -Raw
}
else {
    $profileContent = ''
}

$managedStart = '# BEGIN Windows-Rebuild Node.js commands'
$managedEnd = '# END Windows-Rebuild Node.js commands'

$managedBlock = @"
# BEGIN Windows-Rebuild Node.js commands
function npm {
    `$Launcher = '$npmCommand'
    if (-not (Test-Path -LiteralPath `$Launcher -PathType Leaf)) {
        throw "npm launcher not found: `$Launcher"
    }
    & `$Launcher @args
}

function npx {
    `$Launcher = '$npxCommand'
    if (-not (Test-Path -LiteralPath `$Launcher -PathType Leaf)) {
        throw "npx launcher not found: `$Launcher"
    }
    & `$Launcher @args
}
# END Windows-Rebuild Node.js commands
"@

$startIndex = $profileContent.IndexOf(
    $managedStart,
    [StringComparison]::Ordinal
)

$endIndex = $profileContent.IndexOf(
    $managedEnd,
    [StringComparison]::Ordinal
)

if ($startIndex -ge 0 -and $endIndex -ge $startIndex) {
    $endIndex += $managedEnd.Length

    $profileContent = $profileContent.Substring(0, $startIndex) +
        $managedBlock +
        $profileContent.Substring($endIndex)
}
elseif ($startIndex -ge 0 -or $endIndex -ge 0) {
    throw "Incomplete managed npm/npx block in PowerShell profile. Repair it before continuing."
}
else {
    if (-not [string]::IsNullOrWhiteSpace($profileContent)) {
        $profileContent = $profileContent.TrimEnd() +
            [Environment]::NewLine + [Environment]::NewLine
    }

    $profileContent += $managedBlock + [Environment]::NewLine
}

Set-Content -LiteralPath $profilePath -Value $profileContent -Encoding UTF8

. $profilePath

if ((Get-Command npm).CommandType -ne 'Function') {
    throw 'npm did not resolve to the expected PowerShell function.'
}

if ((Get-Command npx).CommandType -ne 'Function') {
    throw 'npx did not resolve to the expected PowerShell function.'
}

Write-OK "Persistent npm and npx PowerShell commands configured"
Write-Host "PowerShell profile: $profilePath"


Write-Step "Node.js and pnpm installation verification"

Write-OK "Portable Node.js executable verified"
Write-OK "npm command verified"
Write-OK "npx command verified"
Write-OK "Portable pnpm executable verified"
Write-OK "Node.js PATH configured"
Write-OK "pnpm PATH configured"
Write-OK "pnpm store configured"

Write-Host ""
Write-Host "Portable Node.js configuration completed." -ForegroundColor Green
Write-Host "Node.js : $nodeVersion"
Write-Host "npm     : $npmVersion"
Write-Host "npx     : $npxVersion"
Write-Host "pnpm    : $pnpmVersion"
Write-Host "Node.js : $nodeRoot"
Write-Host "pnpm    : $pnpmRoot"
Write-Host "Store   : $pnpmStore"
