<#
.SYNOPSIS
Define the local utility commands.
.DESCRIPTION
Define the local utility commands. The expected result is current session functions.
.EXAMPLE
Get-Help .\DefineUtilityFunctions.ps1 -Full
.NOTES
Name: DefineUtilityFunctions.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: PowerShell
Permissions: Current Windows user
Inputs: PowerShell and caller environment
Outputs: Current session functions
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Current session functions
Recovery: Restore the previous module and reopen PowerShell.
#>
# Utility functions
function monitor-mode {
    & 'D:\Scripts\WSL\SetKaliMonitorMode.ps1' @args
}

function cdl { Set-Location @args }

function which {
    param(
        [Parameter(Mandatory, Position = 0, ValueFromRemainingArguments)]
        [string[]]$Name
    )

    foreach ($Item in $Name) {
        $Commands = @(Get-Command -Name $Item -All -ErrorAction SilentlyContinue)

        if ($Commands.Count -eq 0) {
            Write-Error "Command not found: $Item"
            continue
        }

        foreach ($Command in $Commands) {
            switch ($Command.CommandType) {
                'Application' { $Command.Source }
                'ExternalScript' { $Command.Path }
                'Alias' {
                    if ($Command.ResolvedCommand) {
                        $Command.ResolvedCommand.Source ?? $Command.ResolvedCommand.Name
                    }
                    else {
                        $Command.Definition
                    }
                }
                'Function' { "Function: $($Command.Name)" }
                'Cmdlet' { "Cmdlet: $($Command.Name) [$($Command.Source)]" }
                default { "$($Command.CommandType): $($Command.Name)" }
            }
        }
    }
}
