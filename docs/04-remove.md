# Removing a Tool Cleanly

Use this checklist to remove a portable tool from both `D:` and the `Windows-Rebuild` repository without leaving stale `PATH` entries or broken checks.

## Removal Checklist

1. **Unregister from `Setup-DevelopmentEnvironment.ps1`:**
   - Remove the name from `[ValidateSet(...)]`.
   - Remove its entry from `$componentModules` and from `All`.
2. **Remove health checks** from `apps\HealthCheck.ps1`.
3. **Remove configuration entries** from:
   - `config\environment.json`
   - `config\applications.json`
4. **Delete the script** `apps\<ToolName>.ps1`.
5. **Remove its directory from persistent User `PATH`** safely using `Common.ps1` (creates a backup in `D:\Backup\Windows-Rebuild-State\backups\Environment\` first):

```powershell
. "D:\Backup\Windows-Rebuild\modules\Common.ps1"
Remove-FromPath -Path "D:\Apps\Portable\<ToolName>" -Scope User
```

6. **Delete the tool files** under `D:\Apps\Portable\<ToolName>` (and remove any dedicated cache/data folder only after confirming nothing else uses it).
7. **Verify and commit:**

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```