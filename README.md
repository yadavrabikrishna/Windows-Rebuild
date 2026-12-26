# Windows-Rebuild

Portable Windows 11 development environment stored on `D:\` so tools, SDKs, caches, and data survive Windows reinstalls.

> **AI Assistants (ChatGPT / Claude / etc.):** Read [AGENTS.md](AGENTS.md) before proposing any changes.

## Quick Start

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component All
```

Open a **new** PowerShell window so persistent `PATH` and environment variables load, then verify:

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```

## Repository Structure

```text
D:\Backup\Windows-Rebuild\
├── .gitignore
├── README.md                          # This overview
├── AGENTS.md                          # Rules & map for AI assistants
├── Setup-DevelopmentEnvironment.ps1   # Main orchestrator
├── config\
│   ├── environment.json               # Canonical roots, apps, caches, DB data
│   ├── applications.json              # Launcher & CLI registry
│   └── visual-studio.vsconfig         # Visual Studio workloads
├── modules\
│   ├── Common.ps1                     # Shared helpers (PATH backup, env vars, logging)
│   ├── Preflight.ps1                  # Execution policy, D: check, PATH safety
│   ├── Environment.ps1                # Directories & core env vars
│   └── Applications.ps1               # Launchers & Start Menu shortcuts
├── apps\
│   ├── *.ps1                          # Setup & validation scripts
│   ├── HealthCheck.ps1                # Full environment health check
│   ├── backup\                        # Backup utilities (Backup-OpenCode.ps1)
│   ├── recovery\                      # Recovery scripts (Docker, Visual Studio)
│   └── repair\                        # Repair scripts (DockerStartRepair.ps1)
└── docs\
    ├── 01-layout.md                   # D: drive layout (portable vs. Docker vs. data)
    ├── 02-install.md                  # Fresh rebuild & adding a new tool
    ├── 03-update.md                   # Updating existing tools safely
    ├── 04-remove.md                   # Removing a tool cleanly
    ├── 05-troubleshooting.md          # Common fixes & recovery scripts
    ├── docker-n8n.md                  # Local n8n Docker startup & health check
    └── Enable Long Paths in Windows.txt
```

Runtime state (backups, logs, and audit files) is stored **outside** this repository at:

```text
D:\Backup\Windows-Rebuild-State\
├── audit\
├── backups\
└── logs\
```

## Managed Tools

- **Core:** Git, VS Code, Node.js, pnpm, PHP, Composer, Python 3.15, OpenCode
- **JVM / Mobile:** Java (Oracle JDK 21 default; JDK 17 & 27 present), Android Studio & SDK, Flutter, Expo
- **Build / Containers:** Visual Studio Community 2026 (C++ toolchain), Docker Desktop (+ `n8n` & `n8n-media-tools`)
- **Databases:** MySQL 9.7 (+ Workbench), PostgreSQL 18, MongoDB 9.0
- **Media (Standalone):** FFmpeg / FFprobe, EdgeTTS, yt-dlp

## Documentation

- [D: Drive Layout](docs/01-layout.md)
- [Installation & Rebuild Guide](docs/02-install.md)
- [Updating Existing Tools](docs/03-update.md)
- [Removing a Tool Cleanly](docs/04-remove.md)
- [Troubleshooting & Recovery](docs/05-troubleshooting.md)
- [Local n8n Docker Guide](docs/docker-n8n.md)
- [Enable Long Paths in Windows](docs/Enable%20Long%20Paths%20in%20Windows.txt)