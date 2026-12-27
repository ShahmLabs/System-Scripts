<#
.SYNOPSIS
Define file hyperlinks for SSH terminals.
.DESCRIPTION
Define file hyperlinks for SSH terminals. The expected result is session link command.
.EXAMPLE
Get-Help .\SSHFileLinks.ps1 -Full
.NOTES
Name: SSHFileLinks.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: Terminal hyperlink support
Permissions: Current Windows user
Inputs: Terminal hyperlink support and caller environment
Outputs: Session link command
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Session link command
Recovery: Restore the previous module and reopen PowerShell.
#>
function global:link {
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Path
    )

    $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)

    $peer = if ($env:SSH_CONNECTION) {
        ($env:SSH_CONNECTION -split '\s+')[0]
    } else {
        ''
    }

    # Mobile SSH: plain path, no hyperlink
    if ($peer -eq '192.0.2.1') {
        return $resolved
    }

    # Other SSH clients: plain path
    if ($peer -and $peer -ne '192.0.2.5') {
        return $resolved
    }

    $target = $resolved

    # SSH client requiring drive remapping
    if ($peer -eq '192.0.2.5') {
        $driveMap = @{
            C = 'P'
            D = 'Q'
            F = 'S'
        }

        if ($resolved -notmatch '^([A-Za-z]):(\\.*)$') {
            return $resolved
        }

        $drive = $Matches[1].ToUpperInvariant()
        $suffix = $Matches[2]

        if (-not $driveMap.ContainsKey($drive)) {
            return $resolved
        }

        $target = '{0}:{1}' -f $driveMap[$drive], $suffix
    }

    # Build a file:// URI
    $uri = [Uri]::new($target).AbsoluteUri

    # OSC 8 hyperlink escape sequences
    $esc = [char]27
    $bel = [char]7

    [Console]::WriteLine(
        "$esc]8;;$uri$bel" +
        $resolved +
        "$esc]8;;$bel"
    )
}