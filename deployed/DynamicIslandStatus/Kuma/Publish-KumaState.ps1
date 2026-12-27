<#
.SYNOPSIS
Query local Kuma and publish monitor counts to Dynamic Island.
.NOTES
Name: Publish-KumaState
Component: DynamicIslandStatus
Maintainer: HomeLab
Execution: Windows PowerShell
Trigger: PublishKumaInventory
Parameters: None
Dependencies: Docker Desktop and local Kuma
Permissions: Existing scheduled account
Inputs: Docker context and Kuma query
Outputs: kuma-state.txt
Logging: Publisher result or task history
ExitCodes: See task result and published state
SideEffects: Refreshes local status without changing monitored services
Recovery: Restore the previous publisher and verify its task path
#>
$ErrorActionPreference = 'Stop'
$log = Join-Path $PSScriptRoot 'publisher-result.txt'
$p = $null
try {
    $docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
    $context = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'docker-context.txt')).Trim()
    if ($context -notmatch '^[A-Za-z0-9_.-]{1,128}$') { throw 'Invalid Docker context' }
    $js = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'kuma-counts.js'))
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $docker
    $psi.Arguments = '--context ' + $context + ' exec -i -w /app local-uptime-kuma node --experimental-sqlite -'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = New-Object Diagnostics.Process
    $p.StartInfo = $psi
    if (!$p.Start()) { throw 'Docker process did not start' }
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    $p.StandardInput.Write($js)
    $p.StandardInput.Close()
    if (!$p.WaitForExit(20000)) { $p.Kill(); throw 'Docker query timed out' }
    if (!$out.Wait(2000) -or !$err.Wait(2000)) { throw 'Docker output drain timed out' }
    $result = $out.Result.Trim()
    if ($p.ExitCode -ne 0) { throw ('Docker exit ' + $p.ExitCode + ': ' + (($err.Result -split "`n" | Select-Object -First 3) -join ' ')) }
    if ($result -notmatch '^DIKUMA1(?: [0-9]{1,6}){6}$') { throw 'Invalid Kuma aggregate' }
    $path = Join-Path $PSScriptRoot 'kuma-state.txt'
    $temp = Join-Path $PSScriptRoot 'kuma-state.tmp'
    [IO.File]::WriteAllText($temp,$result,[Text.Encoding]::ASCII)
    if ([IO.File]::Exists($path)) { [IO.File]::Replace($temp,$path,(Join-Path $PSScriptRoot 'kuma-state.previous')) }
    else { [IO.File]::Move($temp,$path) }
    [IO.File]::WriteAllText($log,([datetime]::UtcNow.ToString('o') + ' PASS ' + $result))
    exit 0
} catch {
    [IO.File]::WriteAllText($log,([datetime]::UtcNow.ToString('o') + ' FAIL ' + $_.Exception.Message))
    exit 1
} finally { if ($null -ne $p) { $p.Dispose() } }
