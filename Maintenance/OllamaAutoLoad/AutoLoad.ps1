<#
.SYNOPSIS
Keep the configured Qwen 4B model loaded in local Ollama.
.DESCRIPTION
Poll the running model list every 15 seconds. When the model is absent,
request an empty generation with indefinite retention. Retry API failures
on the next pass. Keep this task disabled while AWAC manages residency.
.EXAMPLE
Get-Help .\AutoLoad.ps1 -Full
.NOTES
Name: AutoLoad.ps1
Component: AI / Ollama
Maintainer: HomeLab
Execution: Background PowerShell worker launched by Launch.vbs
Trigger: \HomeLab\AI\Ollama\PreloadModel at logon when enabled
Parameters: None
Dependencies: PowerShell 7, local Ollama API and qwen3.5:4b-q4_K_M
Permissions: User access to the loopback API on port 11434
Inputs: Loaded models returned by /api/ps
Outputs: Requests to /api/generate when the model is missing
Logging: No worker log. API errors are suppressed.
ExitCodes: Runs until stopped. API failures do not end the loop.
SideEffects: Can reserve model memory indefinitely and compete with AWAC.
Recovery: Stop the worker before returning residency control to AWAC.
#>
$model = 'qwen3.5:4b-q4_K_M'
$base = 'http://127.0.0.1:11434'

while ($true) {
    try {
        $loaded = Invoke-RestMethod `
            -Uri "$base/api/ps" `
            -TimeoutSec 5 `
            -ErrorAction Stop

        $found = @($loaded.models | Where-Object {
            $_.name -eq $model -or $_.model -eq $model
        }).Count -gt 0

        if (-not $found) {
            $body = @{
                model = $model
                prompt = ''
                stream = $false
                keep_alive = -1
            } | ConvertTo-Json

            Invoke-RestMethod `
                -Uri "$base/api/generate" `
                -Method Post `
                -ContentType 'application/json' `
                -Body $body `
                -TimeoutSec 300 `
                -ErrorAction Stop | Out-Null
        }
    }
    catch {
        # Docker or Ollama unavailable. Retry automatically.
    }

    Start-Sleep -Seconds 15
}
