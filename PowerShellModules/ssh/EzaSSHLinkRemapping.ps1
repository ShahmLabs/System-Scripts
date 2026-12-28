<#
.SYNOPSIS
Remap file hyperlinks in remote directory listings.
.DESCRIPTION
Remap file hyperlinks in remote directory listings. The expected result is session eza function.
.EXAMPLE
Get-Help .\EzaSSHLinkRemapping.ps1 -Full
.NOTES
Name: EzaSSHLinkRemapping.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: eza and SSH session variables
Permissions: Current Windows user
Inputs: eza and SSH session variables and caller environment
Outputs: Session eza function
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Session eza function
Recovery: Restore the previous module and reopen PowerShell.
#>
# BEGIN EZA SSH LINK REMAPPING

$script:EzaNativePath = (Get-Command eza -CommandType Application -ErrorAction Stop).Source

function global:eza {
    $peer = if ($env:SSH_CONNECTION) {
        ($env:SSH_CONNECTION -split '\s+')[0]
    } else {
        ''
    }

    if ((!$env:SSH_DRIVE_PEER -or $peer -ne $env:SSH_DRIVE_PEER)) {
        & $script:EzaNativePath @args
        return
    }

    $driveMap = @{
        C = 'P'
        D = 'Q'
        F = 'S'
    }

    $output = @(
        & $script:EzaNativePath @args --hyperlink=always --color=always --icons=always
    )

    $exitCode = $LASTEXITCODE

    # Match complete OSC 8 hyperlinks, not just one URI format
    $osc8Pattern = '(\x1b\]8;[^\x07\x1b]*;)([^\x07\x1b]*)(\x07|\x1b\\)'

    foreach ($line in $output) {
        $rewritten = [regex]::Replace(
            [string]$line,
            $osc8Pattern,
            [System.Text.RegularExpressions.MatchEvaluator]{
                param($m)

                $uri = $m.Groups[2].Value

                # Accept file://C:\path and file:///C:/path
                $fileMatch = [regex]::Match(
                    $uri,
                    '^file:/{2,3}([A-Za-z]):[\\/](.*)$',
                    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
                )

                if (-not $fileMatch.Success) {
                    return $m.Value
                }

                $drive = $fileMatch.Groups[1].Value.ToUpperInvariant()

                if (-not $driveMap.ContainsKey($drive)) {
                    return $m.Value
                }

                $suffix = $fileMatch.Groups[2].Value -replace '/', '\'
                $mappedPath = '{0}:\{1}' -f $driveMap[$drive], $suffix

                $mappedUri = [Uri]::new($mappedPath).AbsoluteUri

                return $m.Groups[1].Value +
                    $mappedUri +
                    $m.Groups[3].Value
            }
        )

        [Console]::WriteLine($rewritten)
    }

    $global:LASTEXITCODE = $exitCode
}

# END EZA SSH LINK REMAPPING
