<#
.SYNOPSIS
Adjust interactive output for mobile SSH sessions.
.DESCRIPTION
Adjust interactive output for mobile SSH sessions. The expected result is session display settings.
.EXAMPLE
Get-Help .\MobileSSHBehavior.ps1 -Full
.NOTES
Name: MobileSSHBehavior.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: SSH environment
Permissions: Current Windows user
Inputs: SSH environment and caller environment
Outputs: Session display settings
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Session display settings
Recovery: Restore the previous module and reopen PowerShell.
#>
# Mobile SSH - Suppress flex
if ($isMobileSSH) {
    Remove-Item Alias:flex -Force -ErrorAction SilentlyContinue
    function global:flex { }
}
