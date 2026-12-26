# Installation & Rebuild Guide

## Fresh Windows Rebuild

1. Confirm the `D:` drive is mounted and contains your existing portable apps and data.
2. Run the rebuild orchestrator in PowerShell:

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component All
```

3. Open a **new** PowerShell window so persistent `PATH` and environment variables load.
4. Run the full health check:

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```

### Components Run Separately (Not in `-Component All`)

Run these individually when needed (some require Administrator PowerShell):

```powershell
.\Setup-DevelopmentEnvironment.ps1 -Component WindowsFeatures
.\Setup-DevelopmentEnvironment.ps1 -Component MySQL
.\Setup-DevelopmentEnvironment.ps1 -Component MySQLWorkbench
.\Setup-DevelopmentEnvironment.ps1 -Component PostgreSQL
```

---

## Adding a New Portable Tool

Follow these 5 steps so the tool stays consistent with the rebuild system:

1. **Place the tool** under `D:\Apps\Portable\<ToolName>\`.
2. **Register paths** in:
   - `config\environment.json` (under `"applications"`)
   - `config\applications.json` (add CLI and optional launcher metadata)
3. **Create `apps\<ToolName>.ps1`** reusing `modules\Common.ps1`:
   - Start with `#Requires -Version 5.1`, `Set-StrictMode -Version Latest`, `$ErrorActionPreference = "Stop"`.
   - Use `Get-EnvironmentConfig`, `Add-ToPath`, `Set-EnvironmentVariableSafe`, `Write-Step`, and `Write-OK`.
   - Never hardcode a Windows username (`C:\Users\<name>\...`).
4. **Wire it into `Setup-DevelopmentEnvironment.ps1`**:
   - Add `"<ToolName>"` to `[ValidateSet(...)]`.
   - Add `<ToolName> = @(...)` to `$componentModules`.
   - Add it to `All = @(...)` if it should run on every rebuild.
5. **Add checks to `apps\HealthCheck.ps1`**, then run:

```powershell
.\Setup-DevelopmentEnvironment.ps1 -Component <ToolName>
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```