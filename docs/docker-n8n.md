### Local n8n — Windows Rebuild and Startup

- **Compose project:** `D:\Dev\Projects\Docker\n8n`
- **Compose file:** `D:\Dev\Projects\Docker\n8n\compose.yml`
- **Persistent data:** `D:\Data\Docker\n8n\data`
- **Backups:** `D:\Backup\Docker\n8n`
- **Local URL:** http://localhost:5678
- **Startup mode:** Docker Desktop starts at Windows sign-in; long-running Compose services use `restart: unless-stopped`.

**Manual startup after rebuild or troubleshooting:**

```powershell
Set-Location 'D:\Dev\Projects\Docker\n8n'
docker compose -f compose.yml up -d
docker compose -f compose.yml ps
```

**Health check:**

```powershell
Invoke-WebRequest -Uri 'http://127.0.0.1:5678/healthz' -UseBasicParsing -TimeoutSec 20 |
    Select-Object StatusCode, Content
```

Expected response: HTTP 200 with `{"status":"ok"}`.

Keep `.env`, the n8n encryption configuration, Compose files, and persistent data backed up securely. The current backup is on the same D: drive, so maintain an additional copy on another drive or secure backup destination.