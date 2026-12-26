# Updating Existing Tools

Use this workflow when upgrading a portable tool on `D:` without breaking `PATH`, environment variables, or rebuild scripts.

## Standard Update Steps

1. **Check the current version** by running the tool (`--version`) or `HealthCheck.ps1`.
2. **Download the new archive** into `D:\Downloads\Installers\`.
3. **Replace or extract** the new version under `D:\Apps\Portable\<ToolName>\`.
   - For side-by-side tools (like `PHP`, `Node.js`, or `Java`), keep the old folder until the new version is verified.
4. **If the folder name or version number changed**, update:
   - `config\environment.json`
   - `config\applications.json`
   - Any version regex or path in `apps\<ToolName>.ps1` and `apps\HealthCheck.ps1`
5. **Re-apply configuration and verify:**

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component <ToolName>
# Open a fresh PowerShell window, then:
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```

6. **Commit your changes in Git** (no `.bak` files needed).

## Special Notes

- **Java:** `D:\Apps\Portable\Java\jdk-21` is configured as default (`JAVA_HOME`) and must remain **first** in persistent User `PATH`. If another script moves `PATH` entries, re-run `.\Setup-DevelopmentEnvironment.ps1 -Component Java`.
- **Databases (MySQL, PostgreSQL, MongoDB):** Back up your data before any major-version upgrade. Never delete or re-initialize existing data directories under `D:\Data\Databases\`.
- **Node.js:** Installed in `D:\Apps\Portable\NodeJS` (version-free folder name). Before replacing the folder, run `npm ls -g --depth=0` to record global packages, then reinstall them afterwards (e.g., `npm install -g @expo/ngrok eas-cli json-server`).