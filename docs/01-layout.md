# D: Drive Layout

This document describes where portable applications, SDKs, caches, data, backups, and the rebuild repository live on `D:`.

## Repository vs. Local State

| Path | Purpose | Tracked in Git? |
|---|---|---|
| `D:\Backup\Windows-Rebuild\` | Scripts, configs, and docs for rebuilding Windows | Yes |
| `D:\Backup\Windows-Rebuild-State\` | Runtime `backups\`, `logs\`, and `audit\` outputs | No (local only) |

## Top-Level `D:` Directories

| Directory | Purpose |
|---|---|
| `D:\Apps\` | Portable tools (`Portable\`), Databases (`Database\MySQL`, `Database\PostgreSQL`, `Database\MongoDB`), SDKs (`SDK\Android`, `SDK\flutter`), Android Studio, Docker, Visual Studio, Utilities |
| `D:\Dev\` | Development projects (`Projects\`, `RN\`) |
| `D:\Data\` | Persistent app & database data (`Android\`, `Databases\`, `Docker\`, `Expo\`, `Media\`, `OpenCode\`) |
| `D:\Packages\` | Package manager caches (`Composer\`, `Flutter\`, `Gradle\`, `npm-cache\`, `Python\`, `VisualStudio\`) |
| `D:\Media\` | Personal media files |
| `D:\Downloads\` | Downloaded installers and archives |
| `D:\Temp\` | Temporary files |
| `D:\Windows Kits\` | Windows SDK installed by Visual Studio (leave in place) |
| `D:\Backup\` | Rebuild repo, local state, SSH keys, Docker & Android backups |

## Standalone vs. Docker Media Tools

`FFmpeg`, `EdgeTTS`, and `yt-dlp` exist in two separate places:

| Setup | Location | Used For |
|---|---|---|
| **Standalone (Windows)** | `D:\Apps\Portable\{FFmpeg, EdgeTTS, yt-dlp}` | Direct CLI use in PowerShell (on User `PATH`) |
| **Docker (`n8n-media-tools`)** | Container image + `D:\Data\Media\{audio, downloads, temp, video}` | `n8n` automation workflows (FastAPI on port `8000`) |

> **Important:** Do **not** delete `D:\Data\Media\` even if its subfolders look empty — they match the `/media/*` directories used by `n8n-media-tools`.