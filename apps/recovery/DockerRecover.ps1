[CmdletBinding()]
param(
    [switch]$InstallIfMissing,
    [ValidateRange(30, 600)]
    [int]$EngineTimeoutSeconds = 240
)

$ErrorActionPreference = 'Stop'

# Fixed, intentional D-drive layout.
$DockerRoot       = 'D:\Apps\Docker\Docker'
$DockerDesktopExe = Join-Path $DockerRoot 'Docker Desktop.exe'
$DockerCli        = Join-Path $DockerRoot 'resources\bin\docker.exe'
$DockerDataRoot   = 'D:\Data\Docker'
$DockerDisk       = Join-Path $DockerDataRoot 'disk\docker_data.vhdx'
$DockerMainDisk   = Join-Path $DockerDataRoot 'main\ext4.vhdx'
$N8nRoot          = 'D:\Dev\Projects\Docker\n8n'
$MainCompose      = Join-Path $N8nRoot 'compose.yml'
$MediaCompose     = Join-Path $N8nRoot 'compose.media.yml'
$EnvFile          = Join-Path $N8nRoot '.env'
$Installer        = 'D:\Downloads\Docker Desktop Installer.exe'
$HealthUrl        = 'http://127.0.0.1:5678/healthz'

function Write-Step {
    param([string]$Message)
    Write-Host "`n=== $Message ===" -ForegroundColor Cyan
}

function Assert-Path {
    param(
        [string]$Path,
        [string]$Description
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "$Description not found: $Path"
    }
}

function Invoke-Docker {
    param([string[]]$Arguments)

    & $DockerCli @Arguments
    $Code = $LASTEXITCODE

    if ($Code -ne 0) {
        throw "Docker command failed (exit $Code): docker $($Arguments -join ' ')"
    }
}

Write-Step '1. Check persistent data and Compose files'

Assert-Path $DockerDataRoot 'Docker data root'
Assert-Path $N8nRoot 'n8n Compose project directory'
Assert-Path $MainCompose 'Main Compose file'
Assert-Path $MediaCompose 'Media-tools Compose overlay'
Assert-Path $EnvFile '.env file'

if (-not (Test-Path -LiteralPath $DockerDisk -PathType Leaf)) {
    Write-Warning "Expected Docker data disk not found: $DockerDisk"
}
# Verify that the current Windows account owns the Docker data disk.
if (Test-Path -LiteralPath $DockerDisk -PathType Leaf) {
    $CurrentIdentity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $CurrentSid = $CurrentIdentity.User.Value
    $CurrentAccount = "$env:USERDOMAIN\$env:USERNAME"

    $DiskAcl = Get-Acl -LiteralPath $DockerDisk
    $DiskOwnerSid = $DiskAcl.GetOwner(
        [System.Security.Principal.SecurityIdentifier]
    ).Value

    Write-Host "Current account:       $CurrentAccount"
    Write-Host "Current account SID:   $CurrentSid"
    Write-Host "Docker disk owner SID: $DiskOwnerSid"

    if ($DiskOwnerSid -ne $CurrentSid) {
        throw @"
Docker data disk ownership does not match the current Windows account.

Disk: $DockerDisk
Current account: $CurrentAccount
Current SID: $CurrentSid
Disk owner SID: $DiskOwnerSid

Stop here. Do not launch Docker Desktop as Administrator.
Inspect the ownership mismatch before applying a targeted repair.
"@
    }

    Write-Host 'Docker data disk ownership check passed.' -ForegroundColor Green
    $Disk = Get-Item -LiteralPath $DockerDisk
    Write-Host "Docker data disk exists: $($Disk.FullName)"
    Write-Host ("Disk file size: {0:N2} GB" -f ($Disk.Length / 1GB))
}

if (-not (Test-Path -LiteralPath $DockerMainDisk -PathType Leaf)) {
    Write-Warning "Docker Desktop system disk not found: $DockerMainDisk"
}
else {
    Write-Host "Docker Desktop system disk exists: $DockerMainDisk"
}

Write-Step '2. Check Docker Desktop installation'

if (-not (Test-Path -LiteralPath $DockerDesktopExe -PathType Leaf)) {
    if (-not $InstallIfMissing) {
        throw @"
Docker Desktop executable is missing.
No installation was attempted.

If this is a Windows-rebuild recovery, first ensure the existing Docker
data disk is safely backed up and its restore procedure is confirmed.
Then rerun with -InstallIfMissing when it is safe to install.
"@
    }

    # Never install over a surviving data disk automatically. The installer
    # must not be allowed to initialize or replace a disk we intend to keep.
    if (Test-Path -LiteralPath $DockerDisk -PathType Leaf) {
        throw @"
Docker Desktop is missing, but the existing Docker data disk is present:
$DockerDisk

Automatic installation has stopped to protect the existing disk.
Do not delete, rename, or overwrite it. Complete the explicit disk-restore
procedure before installing or starting Docker Desktop.
"@
    }

    Assert-Path $Installer 'Docker Desktop installer'

    $IsAdmin = ([Security.Principal.WindowsPrincipal](
        [Security.Principal.WindowsIdentity]::GetCurrent()
    )).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    if (-not $IsAdmin) {
        throw 'Docker Desktop installation requires an elevated PowerShell session.'
    }

    Write-Step 'Install Docker Desktop (no existing Docker data disk detected)'

    $InstallArgs = @(
        'install',
        "--installation-dir=$DockerRoot",
        '--backend=wsl-2',
        "--wsl-default-data-root=$DockerDataRoot",
        '--accept-license'
    )

    $Process = Start-Process -FilePath $Installer `
        -ArgumentList $InstallArgs -Wait -PassThru

    if ($Process.ExitCode -ne 0) {
        throw "Docker Desktop installer failed with exit code $($Process.ExitCode)."
    }

    Assert-Path $DockerDesktopExe 'Docker Desktop executable after installation'
}

Assert-Path $DockerCli 'Docker CLI'

Write-Step '3. Start Docker Desktop if the engine is unavailable'

$EngineReady = $false
try {
    & $DockerCli version --format '{{.Server.Version}}' *> $null
    $EngineReady = ($LASTEXITCODE -eq 0)
}
catch {
    $EngineReady = $false
}

if (-not $EngineReady) {
    $Running = Get-Process -Name 'Docker Desktop' -ErrorAction SilentlyContinue

    if (-not $Running) {
        Start-Process -FilePath $DockerDesktopExe
    }

    $Deadline = (Get-Date).AddSeconds($EngineTimeoutSeconds)

    do {
        Start-Sleep -Seconds 3
        try {
            & $DockerCli version --format '{{.Server.Version}}' *> $null
            $EngineReady = ($LASTEXITCODE -eq 0)
        }
        catch {
            # Docker Desktop may still be starting. Retry until the deadline.
            $EngineReady = $false
        }
    } while (-not $EngineReady -and (Get-Date) -lt $Deadline)
}

if (-not $EngineReady) {
    throw "Docker Engine did not become ready within $EngineTimeoutSeconds seconds. No reset or data deletion was attempted."
}

$ServerVersion = & $DockerCli version --format '{{.Server.Version}}'
if ($LASTEXITCODE -ne 0) {
    throw 'Unable to read Docker Engine version.'
}
Write-Host "Docker Engine: $ServerVersion"

Write-Step '4. Validate both Compose files'

Push-Location $N8nRoot
try {
    & $DockerCli compose -f $MainCompose -f $MediaCompose config --quiet
    if ($LASTEXITCODE -ne 0) {
        throw 'Compose configuration validation failed. The stack was not started.'
    }

    Write-Step '5. Start existing n8n services'

    # Explicitly include the media overlay. No down, prune, or volume deletion.
    & $DockerCli compose -f $MainCompose -f $MediaCompose up -d
    if ($LASTEXITCODE -ne 0) {
        throw 'Compose could not start the stack. Persistent data was not intentionally deleted.'
    }

    Write-Step '6. Verify service status'
    & $DockerCli compose -f $MainCompose -f $MediaCompose ps
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to retrieve Compose service status.'
    }
}
finally {
    Pop-Location
}

Write-Step '7. Verify n8n HTTP health'

$Healthy = $false
$Deadline = (Get-Date).AddSeconds(120)

do {
    try {
        $Response = Invoke-WebRequest -Uri $HealthUrl `
            -UseBasicParsing -TimeoutSec 5

        if ($Response.StatusCode -eq 200 -and
            $Response.Content -match '"status"\s*:\s*"ok"') {
            $Healthy = $true
        }
    }
    catch {
        # n8n may still be starting. Retry until the deadline.
    }

    if (-not $Healthy) {
        Start-Sleep -Seconds 3
    }
} while (-not $Healthy -and (Get-Date) -lt $Deadline)

if (-not $Healthy) {
    throw "The Compose stack was started, but n8n health did not return HTTP 200 with status=ok. Inspect container logs before further recovery."
}

Write-Host "`nDocker recovery completed. n8n health is OK." -ForegroundColor Green
Write-Host "URL: http://127.0.0.1:5678"
