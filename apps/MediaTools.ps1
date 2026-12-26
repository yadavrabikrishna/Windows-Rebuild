#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RebuildRoot "modules\Common.ps1")

Write-Step "Configuring media tools (FFmpeg, EdgeTTS, yt-dlp)"

$config = Get-EnvironmentConfig

$ffmpegRoot  = [string]$config.applications.ffmpeg
$edgeTtsRoot = [string]$config.applications.edgetts
$ytDlpRoot   = [string]$config.applications.ytdlp

$edgeTtsScripts = Join-Path $edgeTtsRoot "venv\Scripts"

$tools = @(
    @{
        Name    = "FFmpeg"
        PathDir = $ffmpegRoot
        Exe     = Join-Path $ffmpegRoot "ffmpeg.exe"
        Args    = @("-version")
    },
    @{
        Name    = "FFprobe"
        PathDir = $ffmpegRoot
        Exe     = Join-Path $ffmpegRoot "ffprobe.exe"
        Args    = @("-version")
    },
    @{
        Name    = "EdgeTTS"
        PathDir = $edgeTtsScripts
        Exe     = Join-Path $edgeTtsScripts "edge-tts.exe"
        Args    = @("--help")
    },
    @{
        Name    = "yt-dlp"
        PathDir = $ytDlpRoot
        Exe     = Join-Path $ytDlpRoot "yt-dlp.exe"
        Args    = @("--version")
    }
)

foreach ($tool in $tools) {
    if (-not (Test-FileExists -Path $tool.Exe)) {
        throw "$($tool.Name) executable not found: $($tool.Exe)"
    }
    Write-OK "$($tool.Name) found: $($tool.Exe)"
}

# Add unique directories to persistent User PATH safely (backs up PATH first)
$pathDirs = @(
    $ffmpegRoot,
    $edgeTtsScripts,
    $ytDlpRoot
) | Select-Object -Unique

foreach ($dir in $pathDirs) {
    Add-ToPath -Path $dir -Scope User
}

# Quick runtime verification
foreach ($tool in $tools) {
    & $tool.Exe @($tool.Args) *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "$($tool.Name) verification failed (exit code $LASTEXITCODE)."
    }
    Write-OK "$($tool.Name) runs successfully"
}

Write-OK "Media tools configuration completed"