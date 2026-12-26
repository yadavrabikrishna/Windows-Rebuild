[CmdletBinding()]
param(
    [ValidateRange(30, 600)]
    [int]$TimeoutSeconds = 180
)

$ErrorActionPreference = 'Stop'

$DockerExe = 'D:\Apps\Docker\Docker\Docker Desktop.exe'
$DataDisk = 'D:\Data\Docker\disk\docker_data.vhdx'
$LogDir = 'D:\Backup\Windows-Rebuild-State\logs'
$LogPath = Join-Path $LogDir (
    'DockerStartRepair-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss')
)

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path $LogPath -Force | Out-Null

function Write-Step {
    param([string]$Message)
    Write-Host "`n[$(Get-Date -Format 'HH:mm:ss')] $Message" -ForegroundColor Cyan
}

function Stop-DockerSafely {
    Write-Step 'Requesting Docker Desktop to stop'
    & docker desktop stop
    if ($LASTEXITCODE -ne 0) {
        Write-Warning 'Docker Desktop stop command returned a non-zero exit code.'
    }
}

function Detach-DockerDataDisk {
    Write-Step "Attempting to detach only: $DataDisk"

    # A file-not-found result can mean this disk is not currently attached.
    # Never use an unqualified "wsl --unmount".
    $Output = & wsl.exe --unmount $DataDisk 2>&1
    $Code = $LASTEXITCODE
    $Output | ForEach-Object { Write-Host "$_" }

    if ($Code -ne 0) {
        Write-Warning 'The disk was not detached by this command. This can be normal if it was not attached.'
    }
}

function Start-DockerAndWait {
    Write-Step 'Launching Docker Desktop'
    Start-Process -FilePath $DockerExe | Out-Null

    $Deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $DockerCli = (Get-Command docker.exe -ErrorAction SilentlyContinue).Source

    if (-not $DockerCli) {
        $Candidate = 'D:\Apps\Docker\Docker\resources\bin\docker.exe'
        if (Test-Path -LiteralPath $Candidate) {
            $DockerCli = $Candidate
        }
    }

    if (-not $DockerCli) {
        throw 'Cannot find docker.exe. Check the Docker CLI installation and PATH.'
    }

    do {
        Start-Sleep -Seconds 5
        & $DockerCli info *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Step 'Docker Engine is responding'
            & $DockerCli version
            & $DockerCli ps -a
            return $true
        }
    } while ((Get-Date) -lt $Deadline)

    return $false
}

try {
    if (-not (Test-Path -LiteralPath $DockerExe)) {
        throw "Docker Desktop executable not found: $DockerExe"
    }

    if (-not (Test-Path -LiteralPath $DataDisk)) {
        throw "Docker data disk not found: $DataDisk. Stop; do not recreate it."
    }

    Write-Step 'Checking the existing Docker data files'
    Get-Item -LiteralPath $DataDisk |
        Select-Object FullName, Length, LastWriteTime |
        Format-List

    Write-Step 'Recovery attempt 1'
    Stop-DockerSafely
    Start-Sleep -Seconds 3
    Detach-DockerDataDisk

    if (Start-DockerAndWait) {
        Write-Host "`nDocker Engine started successfully." -ForegroundColor Green
        return
    }

    Write-Step 'Engine did not respond; making one controlled retry'
    Stop-DockerSafely
    Start-Sleep -Seconds 5
    Detach-DockerDataDisk

    if (Start-DockerAndWait) {
        Write-Host "`nDocker Engine started successfully on retry." -ForegroundColor Green
        return
    }

    throw "Docker Engine did not respond after two attempts. Review $LogPath and the Docker backend logs. No data disk was deleted or recreated."
}
catch {
    Write-Host "`nRECOVERY FAILED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Recovery log: $LogPath" -ForegroundColor Yellow
    throw
}
finally {
    Stop-Transcript | Out-Null
}
