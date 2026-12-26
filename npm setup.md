
Step 1 — Configure your PowerShell profile
-----------------------------------------------
$profilePath = $PROFILE
$profileDirectory = Split-Path -Parent $profilePath

New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null

if (-not (Test-Path -LiteralPath $profilePath)) {
    New-Item -ItemType File -Path $profilePath -Force | Out-Null
}

$profileContent = Get-Content -LiteralPath $profilePath -Raw

$startMarker = "# BEGIN Portable Node.js command aliases"
$endMarker = "# END Portable Node.js command aliases"

$nodeCommandBlock = @'
# BEGIN Portable Node.js command aliases
function npm {
    $npmCommand = if ($env:NODE_ROOT) {
        Join-Path $env:NODE_ROOT "npm.cmd"
    } else {
        "D:\Apps\Portable\node-v24.21.0-win-x64\npm.cmd"
    }

    & $npmCommand @args
}

function npx {
    $npxCommand = if ($env:NODE_ROOT) {
        Join-Path $env:NODE_ROOT "npx.cmd"
    } else {
        "D:\Apps\Portable\node-v24.21.0-win-x64\npx.cmd"
    }

    & $npxCommand @args
}
# END Portable Node.js command aliases
'@

if ($profileContent -match '(?s)# BEGIN Portable Node\.js command aliases.*?# END Portable Node\.js command aliases') {
    $profileContent = [regex]::Replace(
        $profileContent,
        '(?s)# BEGIN Portable Node\.js command aliases.*?# END Portable Node\.js command aliases',
        [System.Text.RegularExpressions.MatchEvaluator]{
            param($match)
            $nodeCommandBlock.TrimEnd()
        }
    )
    Set-Content -LiteralPath $profilePath -Value $profileContent -Encoding UTF8
} else {
    Add-Content -LiteralPath $profilePath -Value "`r`n$nodeCommandBlock" -Encoding UTF8
}

Write-Host "PowerShell profile configured: $profilePath" -ForegroundColor Green


--------------------------------------
Step 2 — Activate the settings
Run:
. $PROFILE
--------------------------------------
Step 3 — Verify the commands
Run these commands without .cmd:

Get-Command npm
Get-Command npx

npm --version
npx --version
node --version


Expected versions:
- Node.js: v24.21.0
- npm: 11.19.0
- npx: 11.19.0

-----------------------------------------------------------------