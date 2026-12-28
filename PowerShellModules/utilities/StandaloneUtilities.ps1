<#
.SYNOPSIS
Define independent local shortcuts.
.DESCRIPTION
Define independent local shortcuts. The expected result is session utility functions.
.EXAMPLE
Get-Help .\StandaloneUtilities.ps1 -Full
.NOTES
Name: StandaloneUtilities.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: GPG and Ollama tools
Permissions: Current Windows user
Inputs: GPG and Ollama tools and caller environment
Outputs: Session utility functions
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Session utility functions
Recovery: Restore the previous module and reopen PowerShell.
#>
# Standalone utility shortcuts


function gpg-startup {
    & (Join-Path $HOME ".custom\gpg-startup.ps1") @args
}



function ollama {
    docker exec -it ollama ollama @args
}

Remove-Item Alias:clear -Force -ErrorAction SilentlyContinue

function global:clear {
    [Console]::Write("`e[2J`e[3J`e[H")
}


function global:snip {
    if ($env:SSH_CONNECTION) {
        Write-Warning 'snip is intended for local Windows Terminal sessions.'
        return
    }

    # Use Windows Terminal keyboard shortcuts
    $wshell = New-Object -ComObject WScript.Shell

    # Select all terminal text
    $wshell.SendKeys('^+a')
    Start-Sleep -Milliseconds 250

    # Copy selected text
    $wshell.SendKeys('^+c')
    Start-Sleep -Milliseconds 250

    # Remove trailing blank lines
    $text = Get-Clipboard -Raw

    if (-not [string]::IsNullOrEmpty($text)) {
        Set-Clipboard -Value $text.TrimEnd()
    }
}

