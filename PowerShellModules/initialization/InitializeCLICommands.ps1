<#
.SYNOPSIS
Define CLI aliases and listing helpers.
.DESCRIPTION
Define CLI aliases and listing helpers. The expected result is session commands.
.EXAMPLE
Get-Help .\InitializeCLICommands.ps1 -Full
.NOTES
Name: InitializeCLICommands.ps1
Component: PowerShellModules
Maintainer: HomeLab
Execution: Imported
Trigger: PowerShell profile
Parameters: None
Dependencies: PowerShell and local CLI tools
Permissions: Current Windows user
Inputs: PowerShell and local CLI tools and caller environment
Outputs: Session commands
Logging: Host output and errors
ExitCodes: Errors propagate to the calling profile
SideEffects: Session commands
Recovery: Restore the previous module and reopen PowerShell.
#>
# CLI program replacements

function Invoke-EzaClickable {
    $esc = [char]27
    $bel = [char]7

    $output = & eza --icons=always --color=always --hyperlink=always @args |
        Out-String -Stream

    foreach ($line in $output) {
        $fixed = [regex]::Replace(
            $line,
            '\x1b]8;([^;]*);(file://)([^\x1b\x07]+)(\x1b\\|\x07)',
            {
                param($match)

                $rawPath = $match.Groups[3].Value
                $rawPath = [uri]::UnescapeDataString($rawPath)

                $uri = ([uri]$rawPath).AbsoluteUri

                return "$esc]8;$($match.Groups[1].Value);$uri$($match.Groups[4].Value)"
            }
        )

        Write-Host $fixed
    }
}

Remove-Alias ls -Force -ErrorAction SilentlyContinue

function ls {
    Invoke-EzaClickable --group-directories-first @args
}

function ll {
    Invoke-EzaClickable -lah --group-directories-first --git @args
}

function tree {
    Invoke-EzaClickable --tree --group-directories-first @args
}

Remove-Alias cat -Force -ErrorAction SilentlyContinue

function cat {
    bat --paging=never @args
}

function find {
    fd @args
}

function grep {
    rg @args
}

function du {
    dust @args
}

function top {
    btm @args
}

# Smart curl: xh by default, curl.exe for curl-specific flags.
Remove-Alias curl -Force -ErrorAction SilentlyContinue

function curl {
    $nativeCurl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $xh = Get-Command xh -CommandType Application -ErrorAction SilentlyContinue

    if (-not $xh) {
        & $nativeCurl @args
        return
    }

    $original = @($args)
    $translated = [System.Collections.Generic.List[string]]::new()
    $positionals = [System.Collections.Generic.List[string]]::new()
    $requestItems = [System.Collections.Generic.List[string]]::new()

    $method = $null
    $usedTranslation = $false
    $useNative = $false

    # These require native curl or have incompatible behavior.
    $nativeOnly = @(
        '-I', '--head',
        '-d', '--data', '--data-raw', '--data-binary',
        '-F', '--form',
        '-o', '--output', '-O', '--remote-name',
        '-s', '--silent', '-S', '--show-error',
        '--compressed', '--max-time', '--retry',
        '--resolve', '--proxy', '--interface',
        '--cacert', '--cert', '--key',
        '-i', '--include', '-v', '--verbose',
        '--fail', '-f', '--fail-with-body',
        '--location-trusted', '--next',
        '--config', '-K', '--cookie', '-b',
        '--cookie-jar', '-c', '--upload-file',
        '-T', '--request-target', '--url',
        '--json', '--data-urlencode'
    )

    # xh-native options allowed without conversion.
    $xhOptions = @(
        '--headers', '--body', '--meta',
        '--follow', '--verify', '--timeout',
        '--download', '--ignore-stdin',
        '--check-status', '--no-check-status',
        '--pretty', '--print', '--offline',
        '--help', '--version'
    )

    for ($i = 0; $i -lt $original.Count; $i++) {
        $arg = [string]$original[$i]

        # Prevent ambiguous combined short flags.
        if ($arg -match '^-[^-].{2,}$') {
            $useNative = $true
            break
        }

        # Detect curl-specific flags before execution.
        foreach ($flag in $nativeOnly) {
            if ($arg -ceq $flag -or
                $arg.StartsWith(
                    "$flag=",
                    [StringComparison]::Ordinal
                )) {
                $useNative = $true
                break
            }
        }

        if ($useNative) { break }

        # Support --option=value as well as --option value.
        $parts = $arg -split '=', 2
        $option = $parts[0]
        $inlineValue = $parts.Count -eq 2

        switch -CaseSensitive ($option) {
            { $_ -in @('-L', '--location') } {
                $translated.Add('--follow')
                $usedTranslation = $true
                continue
            }

            { $_ -in @('-k', '--insecure') } {
                $translated.Add('--verify=no')
                $usedTranslation = $true
                continue
            }

            { $_ -in @(
                '-u', '--user',
                '-H', '--header',
                '-A', '--user-agent',
                '-X', '--request',
                '--connect-timeout'
            ) } {
                if ($inlineValue) {
                    $value = $parts[1]
                }
                else {
                    $i++
                    if ($i -ge $original.Count) {
                        $useNative = $true
                        break
                    }
                    $value = [string]$original[$i]
                }

                if ([string]::IsNullOrEmpty($value)) {
                    $useNative = $true
                    break
                }

                switch ($option) {
                    { $_ -in @('-u', '--user') } {
                        $translated.Add('--auth')
                        $translated.Add($value)
                    }

                    { $_ -in @('-H', '--header') } {
                        if ($value -notmatch '^[^:;]+:.*$') {
                            $useNative = $true
                            break
                        }

                        $requestItems.Add(
                            ($value -replace '^([^:]+):\s*', '$1:')
                        )
                    }

                    { $_ -in @('-A', '--user-agent') } {
                        $requestItems.Add("user-agent:$value")
                    }

                    { $_ -in @('-X', '--request') } {
                        if ($method -or $value -cnotin @(
                            'GET', 'HEAD', 'POST', 'PUT',
                            'PATCH', 'DELETE', 'OPTIONS'
                        )) {
                            $useNative = $true
                            break
                        }

                        $method = $value
                    }

                    '--connect-timeout' {
                        if ($value -notmatch '^\d+(\.\d+)?$') {
                            $useNative = $true
                            break
                        }

                        $translated.Add("--timeout=$value")
                    }
                }

                $usedTranslation = $true
                continue
            }

            default {
                if ($arg.StartsWith('-')) {
                    $knownXh = $false

                    foreach ($xhFlag in $xhOptions) {
                        if ($arg -ceq $xhFlag -or
                            $arg.StartsWith(
                                "$xhFlag=",
                                [StringComparison]::Ordinal
                            )) {
                            $knownXh = $true
                            break
                        }
                    }

                    if (-not $knownXh) {
                        $useNative = $true
                        break
                    }

                    $translated.Add($arg)
                }
                else {
                    $positionals.Add($arg)
                }
            }
        }

        if ($useNative) { break }
    }

    # Only translate simple single-URL requests.
    if ($usedTranslation -and -not $useNative) {
        if ($positionals.Count -ne 1 -or
            $positionals[0] -notmatch '^https?://') {
            $useNative = $true
        }
    }

    # Avoid changing curl's HTTP method behavior on redirects.
    if ($method -and $translated.Contains('--follow')) {
        $useNative = $true
    }

    if ($useNative) {
        & $nativeCurl @original
        return
    }

    # No curl flags to translate: preserve original xh behavior.
    if (-not $usedTranslation) {
        & $xh.Source @original
        return
    }

    # Match ordinary curl output and HTTP error handling.
    # Build the xh command in the correct order:
    # OPTIONS -> METHOD -> URL -> REQUEST ITEMS

    $xhArgs = [System.Collections.Generic.List[string]]::new()

    $xhArgs.Add('--pretty=all')
    $xhArgs.Add('--style=auto')
    $xhArgs.Add('--no-check-status')
    $xhArgs.Add('--ignore-stdin')

    # First: options and their values
    foreach ($item in $translated) {
        $xhArgs.Add($item)
    }

    # Second: optional HTTP method
    if ($method) {
        $xhArgs.Add($method)
    }

    # Third: URL
    foreach ($item in $positionals) {
        $xhArgs.Add($item)
    }

    # Fourth: headers and other request items
    foreach ($item in $requestItems) {
        $xhArgs.Add($item)
    }

    $finalArgs = $xhArgs.ToArray()

    & $xh.Source @finalArgs
}

Set-Alias flex fastfetch

if (Get-Command mingw32-make -ErrorAction SilentlyContinue) {
    Set-Alias make mingw32-make
}