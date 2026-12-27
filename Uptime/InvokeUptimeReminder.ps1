<#
.SYNOPSIS
Check uptime and display the restart reminder.
.DESCRIPTION
Check uptime and display the restart reminder. The expected result is user reminder and monitor.log.
.EXAMPLE
Get-Help .\InvokeUptimeReminder.ps1 -Full
.NOTES
Name: InvokeUptimeReminder.ps1
Component: Uptime
Maintainer: HomeLab
Execution: Scheduled
Trigger: \HomeLab\System\Maintenance\SendRestartReminder
Parameters: Test
Dependencies: Windows session and uptime state
Permissions: Configured task principal
Inputs: Windows session and uptime state and caller environment
Outputs: User reminder and monitor.log
Logging: Task Scheduler history and worker output
ExitCodes: Check host status and worker diagnostics
SideEffects: User reminder and monitor.log
Recovery: Inspect the last run and restore the previous script before retrying.
#>
param([switch]$Test)

$ErrorActionPreference = 'Stop'

$ThresholdHours = 240
$ReminderHours = 12

$StateDir = Join-Path $env:LOCALAPPDATA 'UptimeMonitor'
$StateFile = Join-Path $StateDir 'state.json'
$LogFile = Join-Path $StateDir 'monitor.log'

New-Item -ItemType Directory $StateDir -Force | Out-Null

function Get-AccountPicture {
    $SID = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $Key = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AccountPicture\Users\$SID"
    $Props = Get-ItemProperty $Key -ErrorAction SilentlyContinue

    if (-not $Props) {
        return $null
    }

    $Pictures = [Environment]::GetFolderPath('MyPictures')
    $Destination = Join-Path $Pictures 'UptimeAvatar.jpg'

    foreach ($Size in @(448,424,240,192,1080)) {
        $Source = $Props."Image$Size"

        if (-not $Source -or -not [IO.File]::Exists($Source)) {
            continue
        }

        try {
            # Write bytes to avoid inherited Hidden/System attributes
            $Bytes = [IO.File]::ReadAllBytes($Source)

            if ([IO.File]::Exists($Destination)) {
                [IO.File]::SetAttributes(
                    $Destination,
                    [IO.FileAttributes]::Normal
                )
            }

            [IO.File]::WriteAllBytes($Destination, $Bytes)

            [IO.File]::SetAttributes(
                $Destination,
                [IO.FileAttributes]::Normal
            )

            return $Destination
        }
        catch {
            continue
        }
    }

    return $null
}

try {
    $BootTime = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    $Now = Get-Date
    $Uptime = $Now - $BootTime

    if (-not $Test -and $Uptime.TotalHours -lt $ThresholdHours) {
        exit 0
    }

    $BootId = $BootTime.ToUniversalTime().ToString('o')

    if (-not $Test -and (Test-Path $StateFile)) {
        try {
            $State = Get-Content $StateFile -Raw | ConvertFrom-Json

            if ($State.BootId -eq $BootId) {
                $Elapsed = $Now.ToUniversalTime() -
                    ([datetime]::Parse($State.LastNotice)).ToUniversalTime()

                if ($Elapsed.TotalHours -lt $ReminderHours) {
                    exit 0
                }
            }
        }
        catch {
            # Rebuild invalid notification state
        }
    }

    Import-Module BurntToast -ErrorAction Stop

    $Days = [math]::Floor($Uptime.TotalDays)
    $Hours = $Uptime.Hours
    $Minutes = $Uptime.Minutes

    $Title = 'PC Restart Reminder'
    $Message = "Windows uptime: $Days days, $Hours hours, $Minutes minutes. Click to open shutdown options."

    $Picture = Get-AccountPicture

    $BindingParams = @{
        Children = @(
            (New-BTText -Content $Title)
            (New-BTText -Content $Message)
        )
    }

    if ($Picture) {
        $Image = New-BTImage `
            -Source $Picture `
            -AppLogoOverride `
            -Crop Circle

        $BindingParams['AppLogoOverride'] = $Image
    }

    $Binding = New-BTBinding @BindingParams
    $Visual = New-BTVisual -BindingGeneric $Binding

    $Content = New-BTContent `
        -Visual $Visual `
        -ActivationType Protocol `
        -Launch 'uptime-reminder:shutdown'

    Submit-BTNotification `
        -Content $Content `
        -UniqueIdentifier 'PCUptimeReminder'

    if (-not $Test) {
        @{
            BootId = $BootId
            LastNotice = $Now.ToUniversalTime().ToString('o')
        } | ConvertTo-Json |
            Set-Content $StateFile -Encoding utf8
    }

    if ($Test) {
        Write-Host "Uptime: $($Uptime.TotalHours.ToString('F2')) hours"
        Write-Host "Picture: $Picture"
        Write-Host 'Test notification submitted.'
    }
}
catch {
    Add-Content $LogFile "[$(Get-Date)] $($_.Exception)"
    if ($Test) { throw }
    exit 1
}

