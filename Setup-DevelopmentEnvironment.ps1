#Requires -Version 5.1

[CmdletBinding()]
param(
    [ValidateSet(
        "All",
        "Environment",
        "Git",
        "VSCode",
        "NodeJS",
        "PHP",
        "Composer",
        "Python",
        "Java",
        "Android",
        "Expo",
        "Flutter",
        "VisualStudio",
	    "VisualStudioRecovery",
	    "Docker",
	    "DockerRecover",
        "MySQL",
	    "MySQLWorkbench",
        "PostgreSQL",
        "MongoDB",
        "MediaTools",
        "Blender",
        "WindowsFeatures",
        "Applications",
        "HealthCheck"
    )]
    [string]$Component = "All"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RebuildRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

# ------------------------------------------------------------
# Pre-flight
# ------------------------------------------------------------

$preflightPath = Join-Path $RebuildRoot "modules\Preflight.ps1"

if (-not (Test-Path -LiteralPath $preflightPath -PathType Leaf)) {
    throw "Required pre-flight module not found: $preflightPath"
}

& $preflightPath

Write-Host ""
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host " Windows Development Environment Rebuild" -ForegroundColor Cyan
Write-Host "=============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Rebuild root : $RebuildRoot"
Write-Host "Component    : $Component"
Write-Host "User         : $env:USERNAME"
Write-Host "Profile      : $env:USERPROFILE"
Write-Host ""

$componentModules = @{
    Environment = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        }
    )

    Git = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Git.ps1"
            Name = "Git.ps1"
        }
    )

    VSCode = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\VSCode.ps1"
            Name = "VSCode.ps1"
        }
    )

    NodeJS = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\NodeJS.ps1"
            Name = "NodeJS.ps1"
        }
    )

    PHP = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\PHP.ps1"
            Name = "PHP.ps1"
        }
    )

    Composer = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Composer.ps1"
            Name = "Composer.ps1"
        }
    )

    Python = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Python.ps1"
            Name = "Python.ps1"
        }
    )

    Java = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Java.ps1"
            Name = "Java.ps1"
        }
    )
    Android = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Android.ps1"
            Name = "Android.ps1"
        }
    )
    Expo = @(
        @{
            Path = "apps\Expo.ps1"
            Name = "Expo.ps1"
        }
    )

    Flutter = @(@{Path="apps\Flutter.ps1";Name="Flutter.ps1"})

    WindowsFeatures = @(
        @{
            Path = "apps\WindowsFeatures.ps1"
            Name = "WindowsFeatures.ps1"
        }
    )
    VisualStudio = @(
        @{ Path = "apps\VisualStudio.ps1"; Name = "VisualStudio.ps1" }
    )
    VisualStudioRecovery = @(
        @{
            Path = "apps\recovery\RecoverVisualStudio.ps1"
            Name = "RecoverVisualStudio.ps1"
        }
    )
    Applications = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "modules\Applications.ps1"
            Name = "Applications.ps1"
        }
    )

    DockerRecover = @(
        @{
            Path = "apps\recovery\DockerRecover.ps1";
            Name = "DockerRecover.ps1"
        }
    )
    Docker = @(
        @{ 
            Path = "apps\Docker.ps1";
            Name = "Docker.ps1" 
        }
    )

    MySQL = @(
        @{
            Path = "apps\MySQL.ps1"
            Name = "MySQL.ps1"
        }
    )

	MySQLWorkbench = @(
        @{
            Path = "apps\MySQLWorkbench.ps1"
            Name = "MySQLWorkbench.ps1"
        }
    )	

    PostgreSQL = @(
        @{
            Path = "apps\PostgreSQL.ps1"
            Name = "PostgreSQL.ps1"
        }
    )

    MongoDB = @(
        @{
            Path = "apps\MongoDB.ps1"
            Name = "MongoDB.ps1"
        }
    )

    MediaTools = @(
        @{
            Path = "apps\MediaTools.ps1"
            Name = "MediaTools.ps1"
        }
    )

    Blender = @(
        @{
            Path = "apps\Blender.ps1"
            Name = "Blender.ps1"
        }
    )
    
    HealthCheck = @(
        @{
            Path = "apps\HealthCheck.ps1"
            Name = "HealthCheck.ps1"
        }
    )

    All = @(
        @{
            Path = "modules\Environment.ps1"
            Name = "Environment.ps1"
        },
        @{
            Path = "apps\Git.ps1"
            Name = "Git.ps1"
        },
        @{
            Path = "apps\VSCode.ps1"
            Name = "VSCode.ps1"
        },
        @{
            Path = "apps\NodeJS.ps1"
            Name = "NodeJS.ps1"
        },
        @{
            Path = "apps\PHP.ps1"
            Name = "PHP.ps1"
        },
        @{
            Path = "apps\Composer.ps1"
            Name = "Composer.ps1"
        },
        @{
            Path = "apps\Python.ps1"
            Name = "Python.ps1"
        },
        @{
            Path = "apps\Java.ps1"
            Name = "Java.ps1"
        },
        @{
            Path = "apps\Android.ps1"
            Name = "Android.ps1"
        },
        @{
            Path = "apps\Expo.ps1"
            Name = "Expo.ps1"
        },
        @{
            Path = "apps\Flutter.ps1"
            Name = "Flutter.ps1"
        },
        @{
            Path = "apps\VisualStudio.ps1"
            Name = "VisualStudio.ps1"
        },
        @{
            Path = "apps\MongoDB.ps1"
            Name = "MongoDB.ps1"
        },
        @{
            Path = "apps\MediaTools.ps1"
            Name = "MediaTools.ps1"
        },
        @{
            Path = "apps\Blender.ps1"
            Name = "Blender.ps1"
        },
        @{ 
            Path = "apps\Docker.ps1";
            Name = "Docker.ps1"
        },
        @{
            Path = "modules\Applications.ps1"
            Name = "Applications.ps1"
        }
    )
}

$modules = $componentModules[$Component]

Write-Host "Planned execution:" -ForegroundColor Cyan

$index = 1
foreach ($module in $modules) {
    Write-Host "  $index. $($module.Name)"
    $index++
}

Write-Host ""

foreach ($module in $modules) {

    $modulePath = Join-Path $RebuildRoot $module.Path

    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Required module not found: $modulePath"
    }

    Write-Host ""
    Write-Host "==> Running $($module.Name)" -ForegroundColor Yellow
    Write-Host ""

    try {
        & $modulePath
    }
    catch {
        Write-Host ""
        Write-Host "[FAIL] Module failed: $($module.Name)" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        throw
    }

    Write-Host ""
    Write-Host "[OK] Module completed: $($module.Name)" -ForegroundColor Green
}

Write-Host ""
Write-Host "=============================================" -ForegroundColor Green

if ($Component -eq "HealthCheck") {
    Write-Host " HEALTH CHECK COMPLETED" -ForegroundColor Green
}
else {
    Write-Host " ORCHESTRATOR COMPLETED SUCCESSFULLY" -ForegroundColor Green
}

Write-Host " Component: $Component" -ForegroundColor Green
Write-Host "=============================================" -ForegroundColor Green
Write-Host ""

if ($Component -eq "All") {
    Write-Host "Recommended next step: run HealthCheck from a fresh PowerShell process after persistent environment changes." -ForegroundColor Cyan
    Write-Host ""
}

