# Troubleshooting & Recovery

## Common Issues

### 1. Changes to `PATH` or environment variables don't show up
Persistent User environment changes do not automatically update already-open terminals. **Open a new PowerShell window** and re-check.

### 2. HealthCheck fails: `JDK 21 bin is not first in User PATH`
Run the Java component to move `D:\Apps\Portable\Java\jdk-21\bin` back to the front of persistent User `PATH`:

```powershell
Set-Location "D:\Backup\Windows-Rebuild"
.\Setup-DevelopmentEnvironment.ps1 -Component Java
.\Setup-DevelopmentEnvironment.ps1 -Component HealthCheck
```

### 3. PowerShell blocks script execution
`modules\Preflight.ps1` checks and sets `CurrentUser` execution policy to `RemoteSigned`. You can verify it with:

```powershell
Get-ExecutionPolicy -List
```

### 4. Windows Long Paths
See [Enable Long Paths in Windows.txt](Enable%20Long%20Paths%20in%20Windows.txt) for enabling Win32 long-path support (helpful for `node_modules`, Flutter, and Android builds).

## Recovery, Repair & Backup Scripts

| Script | Purpose |
|---|---|
| `apps\recovery\DockerRecover.ps1` | Verifies Docker disk ownership and restarts the `n8n` Compose stack safely |
| `apps\recovery\RecoverVisualStudio.ps1` | Read-only assessment of Visual Studio registration, MSVC compiler, and Windows SDK |
| `apps\repair\DockerStartRepair.ps1` | Safely detaches and restarts the Docker WSL data disk when the engine hangs |
| `apps\backup\Backup-OpenCode.ps1` | Creates a timestamped backup of OpenCode config, data, and Desktop profile in `D:\Backup\Windows-Rebuild-State\backups\OpenCode\` |

For `n8n` Docker startup and health checks, see [docker-n8n.md](docker-n8n.md).