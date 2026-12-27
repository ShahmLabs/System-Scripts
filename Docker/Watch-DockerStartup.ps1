<#
.SYNOPSIS
Check whether Docker started after boot.
.DESCRIPTION
Check whether Docker started after boot. The expected result is recovery attempts and watchdog.log.
.EXAMPLE
Get-Help .\Watch-DockerStartup.ps1 -Full
.NOTES
Name: Watch-DockerStartup.ps1
Component: Docker
Maintainer: HomeLab
Execution: Scheduled
Trigger: \HomeLab\Docker\MonitorBoot
Parameters: None
Dependencies: Docker Desktop
Permissions: Configured task principal
Inputs: Docker Desktop and caller environment
Outputs: Recovery attempts and watchdog.log
Logging: Task Scheduler history and worker output
ExitCodes: Check host status and worker diagnostics
SideEffects: Recovery attempts and watchdog.log
Recovery: Inspect the last run and restore the previous script before retrying.
#>
$ErrorActionPreference = 'Continue'

$root = Join-Path $env:LOCALAPPDATA 'ShahmDockerWatchdog'
$log = Join-Path $root 'watchdog.log'
$marker = Join-Path $root 'last-successful-boot.txt'
New-Item -ItemType Directory -Path $root -Force | Out-Null

function Write-Log($message) {
    Add-Content -LiteralPath $log -Value (
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $message"
    )
}

$boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
$bootId = $boot.ToString('o')

if ((Test-Path $marker) -and
    ((Get-Content $marker -Raw).Trim() -eq $bootId)) {
    exit 0
}

$remaining = 60 - ((Get-Date) - $boot).TotalSeconds
if ($remaining -gt 0) {
    Start-Sleep -Seconds ([int][math]::Ceiling($remaining))
}

$docker = (Get-Command docker.exe -ErrorAction SilentlyContinue).Source

if (-not $docker) {
    $docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
}

$desktop = @(
    'C:\Program Files\Docker\Docker\Docker Desktop.exe'
    "$env:LOCALAPPDATA\Programs\DockerDesktop\Docker Desktop.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

function Invoke-DockerCommand([string[]]$Arguments) {
    try {
        $p = Start-Process -FilePath $docker `
            -ArgumentList $Arguments `
            -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput "$root\stdout.tmp" `
            -RedirectStandardError "$root\stderr.tmp"

        if (-not $p.WaitForExit(20000)) {
            $p.Kill()
            return $false
        }

        return ($p.ExitCode -eq 0)
    }
    catch {
        return $false
    }
}

function Test-Docker {
    return Invoke-DockerCommand @(
        'info', '--format', '{{.ServerVersion}}'
    )
}

Write-Log 'Boot watchdog started.'
$attempt = 0

# Bounded recovery: allow up to 15 minutes after the boot grace period.
$recoveryDeadline = (Get-Date).AddMinutes(15)
while ((Get-Date) -lt $recoveryDeadline) {
    if (Test-Docker) {
        Set-Content -LiteralPath $marker -Value $bootId
        Write-Log 'Docker engine healthy. Watchdog exiting.'
        exit 0
    }

    $attempt++
    Write-Log "Engine unavailable. Attempt $attempt."

    if ($attempt % 4 -eq 0) {
        Write-Log 'Attempting Docker Desktop restart.'
        $ok = Invoke-DockerCommand @(
            'desktop', 'restart', '--detach', '--timeout', '20'
        )
    }
    else {
        $ok = Invoke-DockerCommand @(
            'desktop', 'start', '--detach', '--timeout', '20'
        )
    }

    if (-not $ok -and $desktop -and
        -not (Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue)) {
        try {
            Start-Process -FilePath $desktop
            Write-Log 'Launched Docker Desktop executable.'
        }
        catch {
            Write-Log "Launch failed: $_"
        }
    }

    $remainingSeconds = ($recoveryDeadline - (Get-Date)).TotalSeconds
    if ($remainingSeconds -gt 0) {
        Start-Sleep -Seconds ([int][math]::Ceiling([math]::Min(30, $remainingSeconds)))
    }
}

# Final check avoids reporting a failure if Docker recovered at the deadline.
if (Test-Docker) {
    Set-Content -LiteralPath $marker -Value $bootId
    Write-Log 'Docker engine healthy at deadline. Watchdog exiting.'
    exit 0
}
Write-Log 'FAILED: Docker engine unavailable after 15-minute recovery window.'
exit 1
