# AGENTS.md — Windows-Rebuild Guidelines

This repository (`D:\Backup\Windows-Rebuild`) is the source of truth for a portable Windows 11 development environment on `D:`.

## Mandatory Rules
1. **Read before editing:** `config\environment.json`, `config\applications.json`, `modules\Common.ps1`, and the relevant script in `apps\`.
2. **Never hardcode usernames** (`C:\Users\<name>\...`). Always use `$env:USERPROFILE`, `$env:APPDATA`, `$env:LOCALAPPDATA`.
3. **Keep runtime state out of this repo.** Backups, logs, and audits live in `D:\Backup\Windows-Rebuild-State\`.
4. **Reuse `modules\Common.ps1`** (`Add-ToPath`, `Set-EnvironmentVariableSafe`, `Ensure-Directory`, `Write-Step`, `Write-OK`, `Write-RebuildLog`). Never edit persistent `PATH` without backing it up first.
5. **Preserve idempotency:** detect -> validate -> configure only if missing -> verify -> log.
6. **Do not delete `D:\Data\Media\`** (`audio`, `downloads`, `temp`, `video`) — it is used by the `n8n-media-tools` Docker container.
7. **Do not initialize or overwrite existing database clusters** (`MySQL`, `PostgreSQL`, `MongoDB`) or Docker VHDX disks.
8. **Use Git for history** — do not create `.bak` files inside this repo.

## Key Files
- `Setup-DevelopmentEnvironment.ps1` — main orchestrator (`-Component <Name>`)
- `config\environment.json` — canonical roots, app paths, caches, DB data, Android paths
- `config\applications.json` — launcher/CLI registry
- `modules\Common.ps1` — shared helpers (`BackupRoot` / `LogRoot` point to `D:\Backup\Windows-Rebuild-State\`)
- `apps\HealthCheck.ps1` — full environment verification
- `docs\` — layout, install, update, remove, Docker/n8n, troubleshooting guides

## File Reference

### Root
- `Setup-DevelopmentEnvironment.ps1` — Main orchestrator (`-Component <Name>`)
- `README.md` — Short overview, quick-start, and doc links
- `AGENTS.md` — Rules & file map for AI assistants

### `config\`
- `environment.json` — Canonical `D:\` roots, app paths, package caches, DB data, Android paths
- `applications.json` — GUI/CLI registry used to create Start Menu shortcuts (Windows Search)
- `visual-studio.vsconfig` — Visual Studio 2026 workload config (used by `InstallVisualStudio.ps1` & `RecoverVisualStudio.ps1`)

### `modules\`
- `Preflight.ps1` — Checks execution policy (`RemoteSigned`), `D:` availability, required files, and User `PATH` safety
- `Common.ps1` — Shared helpers (`Add-ToPath`, `Remove-FromPath`, `Set-EnvironmentVariableSafe`, `Ensure-Directory`, logging, `BackupRoot`/`LogRoot`)
- `Environment.ps1` — Creates canonical directories and sets core persistent env vars (`DEV_ROOT`, `ANDROID_HOME`, etc.)
- `Applications.ps1` — Reads `config\applications.json` to create Start Menu shortcuts and optional `.cmd` launchers

### `apps\`
- `apps\*.ps1` — One script per tool/runtime to validate and configure it on `D:`
- `apps\HealthCheck.ps1` — Full read-only environment verification (`-Component HealthCheck`)
- `apps\backup\` — Backup utilities (`Backup-OpenCode.ps1`)
- `apps\recovery\` — Recovery scripts (`DockerRecover.ps1`, `RecoverVisualStudio.ps1`)
- `apps\repair\` — Repair scripts (`DockerStartRepair.ps1`)

### `docs\`
- `01-layout.md` — `D:\` drive map (portable vs. Docker vs. data)
- `02-install.md` — Fresh Windows rebuild & adding a new tool
- `03-update.md` — Updating existing tools safely
- `04-remove.md` — Removing a tool cleanly
- `05-troubleshooting.md` — Common fixes & recovery script guide
- `docker-n8n.md` — Local `n8n` Docker startup & health check
- `Enable Long Paths in Windows.txt` — Enabling Win32 long-path support