<#
.SYNOPSIS
Read the grouped AWAC controller state for Dynamic Island.
.NOTES
Name: Publish-AwacState
Component: DynamicIslandStatus
Maintainer: HomeLab
Execution: Windows PowerShell
Trigger: PublishAWACStatus
Parameters: None
Dependencies: Task Scheduler COM
Permissions: Existing scheduled account
Inputs: StartController task status
Outputs: awac-state.txt
Logging: Publisher result or task history
ExitCodes: See task result and published state
SideEffects: Refreshes local status without changing monitored services
Recovery: Restore the previous publisher and verify its task path
#>
$ErrorActionPreference = 'Stop'
$state = 'ERROR'
try {
    $svc = New-Object -ComObject Schedule.Service
    $svc.Connect()
    $task = $svc.GetFolder('\HomeLab\Applications\AWAC').GetTask('StartController')
    if (-not $task.Enabled) { $state = 'DISABLED' }
    else {
        $state = switch ([int]$task.State) {
            2 { 'QUEUED' }
            3 { 'READY' }
            4 { 'RUNNING' }
            default { 'ERROR' }
        }
    }
} catch {
    if ($_.Exception.HResult -eq -2147024894) { $state = 'NOTFOUND' }
}
$path = Join-Path $PSScriptRoot 'awac-state.txt'
$temp = Join-Path $PSScriptRoot 'awac-state.tmp'
[IO.File]::WriteAllText($temp,$state,[Text.Encoding]::ASCII)
if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp,$path,(Join-Path $PSScriptRoot 'awac-state.previous')) }
else { [IO.File]::Move($temp,$path) }