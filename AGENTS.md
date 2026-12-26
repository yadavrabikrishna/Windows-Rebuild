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