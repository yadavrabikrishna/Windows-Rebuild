Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\..\modules\Common.ps1"

Write-Step "Python"

$config = Get-EnvironmentConfig

if ($null -eq $config.applications.python) {
    throw "Python application root is missing from config\environment.json."
}

if ($null -eq $config.packageCaches.python) {
    throw "Python package cache root is missing from config\environment.json."
}

if ($null -eq $config.roots.projects) {
    throw "Projects root is missing from config\environment.json."
}

$PythonRoot = [string]$config.applications.python
$PythonRuntime = Join-Path $PythonRoot 'Python315'
$PythonExe = Join-Path $PythonRuntime 'python.exe'
$PythonScripts = Join-Path $PythonRuntime 'Scripts'

$PythonPackages = [string]$config.packageCaches.python
$PythonManagerMsix = Join-Path $PythonPackages 'python-manager-26.4.msix'
$PipCache = Join-Path $PythonPackages 'pip-cache'
$ProjectsRoot = [string]$config.roots.projects

Ensure-Directory $PythonRoot
Ensure-Directory $PythonPackages
Ensure-Directory $PipCache
Ensure-Directory $ProjectsRoot

# ------------------------------------------------------------
# Recover Python only if the D: runtime is missing
# ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $PythonExe -PathType Leaf)) {
    if (Test-Path -LiteralPath $PythonRuntime) {
        throw "Python runtime directory exists but python.exe is missing. Automatic overwrite is disabled: $PythonRuntime"
    }

    Write-WarnMessage "Python 3.15 is missing. Starting D: recovery."

    $managerPackage = Get-AppxPackage -Name 'PythonSoftwareFoundation.PythonManager'

    if ($null -eq $managerPackage) {
        if (-not (Test-Path -LiteralPath $PythonManagerMsix -PathType Leaf)) {
            throw "Cannot recover Python: Manager MSIX is missing: $PythonManagerMsix"
        }

        Write-Host "Installing Python Install Manager from the saved D: installer."
        Add-AppxPackage -Path $PythonManagerMsix

        $managerPackage = Get-AppxPackage -Name 'PythonSoftwareFoundation.PythonManager'

        if ($null -eq $managerPackage) {
            throw "Python Manager installation did not complete successfully."
        }
    }
    else {
        Write-OK "Python Install Manager is already installed."
    }

    $ManagerExe = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\py.exe'

    if (-not (Test-Path -LiteralPath $ManagerExe -PathType Leaf)) {
        $managerCommand = Get-Command 'py.exe' -ErrorAction SilentlyContinue

        if ($null -ne $managerCommand -and
            $managerCommand.CommandType -eq 'Application') {
            $ManagerExe = $managerCommand.Source
        }
        else {
            throw "Python Manager is installed but py.exe is not available. Open a new PowerShell session and rerun this component."
        }
    }

    # Explicit target is essential: do not use the default runtime location.
    Ensure-Directory (Split-Path -Parent $PythonRuntime)

    Write-Host "Restoring Python 3.15 to: $PythonRuntime"
    & $ManagerExe install "--target=$PythonRuntime" "3.15"

    if ($LASTEXITCODE -ne 0) {
        throw "Python Manager failed to install Python 3.15 to D:."
    }
}

# ------------------------------------------------------------
# Validate the D: runtime
# ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $PythonExe -PathType Leaf)) {
    throw "Python executable is missing: $PythonExe"
}

$PythonVersion = & $PythonExe --version 2>&1

if ($LASTEXITCODE -ne 0 -or $PythonVersion -notmatch '^Python 3\.15\.\d+(\s|$)') {
    throw "Python runtime failed validation or is not Python 3.15.x: $PythonVersion"
}

Write-Host $PythonVersion
Write-OK "Python 3.15 is working from D:."

$PipVersion = & $PythonExe -m pip --version 2>&1

if ($LASTEXITCODE -ne 0) {
    throw "python -m pip failed: $PipVersion"
}

Write-Host $PipVersion
Write-OK "pip is working."

$VenvModule = & $PythonExe -c "import venv; print(venv.__file__)" 2>&1

if ($LASTEXITCODE -ne 0) {
    throw "Python venv module is unavailable: $VenvModule"
}

Write-Host $VenvModule
Write-OK "venv is working."

# ------------------------------------------------------------
# Package cache and PATH
# ------------------------------------------------------------

Set-EnvironmentVariableSafe -Name 'PIP_CACHE_DIR' -Value $PipCache
$env:PIP_CACHE_DIR = $PipCache

Add-ToPath -Path $PythonRuntime -Scope 'User'

if (Test-Path -LiteralPath $PythonScripts -PathType Container) {
    Add-ToPath -Path $PythonScripts -Scope 'User'
}
else {
    Write-WarnMessage "Scripts directory is not present yet; this is not a runtime failure."
}

Write-Host ""
Write-Host "Python configuration:" -ForegroundColor Cyan
Write-Host "  Root       : $PythonRoot"
Write-Host "  Runtime    : $PythonRuntime"
Write-Host "  Executable : $PythonExe"
Write-Host "  Packages   : $PythonPackages"
Write-Host "  Pip cache  : $PipCache"
Write-Host "  Projects   : $ProjectsRoot"
Write-Host ""

Write-OK "Python configuration completed."