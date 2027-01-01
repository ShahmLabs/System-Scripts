# UnifiedNotificationCallerV1
param([Parameter(Mandatory)][ValidateSet('Updates','GPG','TestUpdates')][string]$Mode)
$script:testUpdates = $Mode -eq 'TestUpdates'
if ($script:testUpdates) { $Mode = 'Updates' }
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSCommandPath
$logDir = Join-Path $root 'Logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$log = Join-Path $logDir "$Mode-$stamp.log"
$script:begin = Get-Date
function Write-Log([string]$Message) { "$(Get-Date -Format o) $Message" | Add-Content -LiteralPath $log -Encoding UTF8 }
function Get-Webhook {
    $encrypted = Get-Content -LiteralPath (Join-Path $root "$Mode-webhook.dpapi") -Raw
    $secret = ConvertTo-SecureString -String $encrypted.Trim()
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}
function Send-Discord([string]$Title,[string]$Description,[int]$Color,[array]$Fields=@()) {
    $embed = @{ title=$Title; description=$Description; color=$Color
        timestamp=(Get-Date).ToUniversalTime().ToString('o')
        footer=@{text="Windows Maintenance | $env:COMPUTERNAME"} }
    if ($Fields.Count) { $embed.fields = @($Fields) }
    $namePath = Join-Path $root "$Mode-webhook-name.txt"
    $webhookName = (Get-Content -LiteralPath $namePath -Raw).Trim()
    $agent = if ($Mode -eq 'GPG') { 'GPG' } else { 'WinGet' }
    $message = "HomeLab maintenance report from $agent"
    # Discord content and embed are sent in one webhook POST, not two separate messages.
    $json = @{username=$webhookName;content=$message;allowed_mentions=@{parse=@()};embeds=@($embed)} | ConvertTo-Json -Depth 9 -Compress
    $uri = Get-Webhook
    for ($attempt=1; $attempt -le 3; $attempt++) {
        try { & 'D:\Docker\Maintenance\Notification-ServiceAPI\Submit-UnifiedEvent.ps1' -Source $agent -PayloadJson $json -DestinationUrl $uri | Out-Null; return }
        catch { Write-Log "Discord attempt $attempt failed: $($_.Exception.Message)"; if ($attempt -eq 3) { throw }; Start-Sleep -Seconds (3 * $attempt) }
    }
}
if ($script:testUpdates) {
    Send-Discord 'Windows Updates | Detected [TEST]' 'Simulated update detected. No applications will be modified.' 3447003
    Send-Discord 'Windows Updates | Complete [TEST]' 'Simulated update completed. Discord notification test only.' 3066993
    Write-Log 'WinGet Discord test notifications delivered successfully.'
    exit 0
}
function Field([string]$Name,[string]$Value,[bool]$Inline=$true) {
    if ($Value.Length -gt 1024) { $Value = $Value.Substring(0,1010) + "`n... (see local log)" }
    @{name=$Name;value=$Value;inline=$Inline}
}
function Invoke-Winget([string[]]$Arguments) {
    Write-Log "winget $($Arguments -join ' ')"
    $portable = $false
    if ($Arguments.Count -ge 4 -and $Arguments[0] -eq 'upgrade' -and $Arguments[1] -eq '--id' -and
            $Arguments[2] -match '^[A-Za-z0-9][A-Za-z0-9._-]{0,99}\z' -and $Arguments[3] -eq '--exact') {
        $source = 'Microsoft.Winget.Source_8wekyb3d8bbwe'
        $key = "Software\Microsoft\Windows\CurrentVersion\Uninstall\$($Arguments[2])_$source"
        if (Test-Path -LiteralPath "HKCU:\$key") {
            $entry = Get-ItemProperty -LiteralPath "HKCU:\$key"
            $portable = $entry.WinGetPackageIdentifier -eq $Arguments[2] -and
                $entry.WinGetSourceIdentifier -eq $source -and $entry.WinGetInstallerType -eq 'portable' -and
                !(Test-Path -LiteralPath "HKLM:\$key")
        }
    }
    if ($portable) {
        Write-Log "User portable package $($Arguments[2]) scope=user"
        $exe = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        $output = & 'C:\Program Files\gsudo\Current\gsudo.exe' --direct --integrity Medium $exe @Arguments --scope user --source winget 2>&1 | Out-String -Width 240
    } else {
        $output = & winget.exe @Arguments 2>&1 | Out-String -Width 240
    }
    $code = $LASTEXITCODE
    Write-Log "Exit: $code`n$output"
    [pscustomobject]@{Code=$code;Text=[string]$output}
}
function Get-Upgrades {
    $r = Invoke-Winget -Arguments @('upgrade','--accept-source-agreements','--disable-interactivity')
    $t = [regex]::Replace($r.Text, '\x1B\[[0-9;]*[A-Za-z]', '')
    $lines = @($t -split "`r?`n")
    $header = -1
    for ($i=0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^Name\s+Id\s+Version\s+Available(?:\s+Source)?\s*$') { $header = $i; break }
    }
    if ($header -lt 0) {
        if ($r.Code -eq 0 -and $t -match '(?i)No applicable (?:upgrade|update)|No available upgrades|No newer package versions|No installed package found matching|No upgrades available') { return @() }
        throw "Could not parse WinGet update list. Exit=$($r.Code). See $log"
    }
    # WinGet displays a fixed-width table. Split using the COLUMN POSITIONS of
    # its header, not two-or-more spaces, which fails when adjacent columns are tight.
    $h = $lines[$header]
    $idAt = $h.IndexOf('Id',4)
    $verAt = $h.IndexOf('Version',$idAt+2)
    $availableAt = $h.IndexOf('Available',$verAt+7)
    $sourceAt = $h.IndexOf('Source',$availableAt+9)
    if ($idAt -lt 0 -or $verAt -lt 0 -or $availableAt -lt 0) { throw 'WinGet columns not recognized.' }
    $items = @()
    for ($i=$header+1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if (-not $line.Trim() -or $line -match '^[-\s]+$') { continue }
        if ($line -match '^\s*\d+ upgrades? available|^The following|^\d+ package|^No ') { break }
        $padded = $line.PadRight([Math]::Max(250,$sourceAt+20))
        $name = $padded.Substring(0,$idAt).Trim()
        $id = $padded.Substring($idAt,$verAt-$idAt).Trim()
        $current = $padded.Substring($verAt,$availableAt-$verAt).Trim()
        $target = if ($sourceAt -gt $availableAt) {
            $padded.Substring($availableAt,$sourceAt-$availableAt).Trim()
        } else { $padded.Substring($availableAt).Trim() }
        if ($name -and $id -match '^[\w][\w.+-]+$' -and $current -and $target) {
            $items += [pscustomobject]@{Name=$name;Id=$id;Current=$current;Target=$target}
        } else {
            Write-Log "Skipped unparsable WinGet row: $line"
        }
    }
    # WinGet's total includes explicitly targeted upgrades.
    # Count those separately without adding them to automatic updates.
    $explicitCount = 0

    $explicitHeading = -1

    for ($j = 0; $j -lt $lines.Count; $j++) {
        if ($lines[$j] -match '^The following packages have an upgrade available, but require explicit targeting') {
            $explicitHeading = $j
            break
        }
    }

    if ($explicitHeading -ge 0) {
        $explicitHeader = -1

        for ($j = $explicitHeading + 1; $j -lt $lines.Count; $j++) {
            if ($lines[$j] -match '^Name\s+Id\s+Version\s+Available(?:\s+Source)?\s*$') {
                $explicitHeader = $j
                break
            }
        }

        if ($explicitHeader -lt 0) {
            throw "Explicit-targeting table could not be parsed. See $log"
        }

        $eh = $lines[$explicitHeader]
        $eid = $eh.IndexOf('Id', 4)
        $ever = $eh.IndexOf('Version', $eid + 2)
        $eavail = $eh.IndexOf('Available', $ever + 7)
        $esource = $eh.IndexOf('Source', $eavail + 9)

        if ($eid -lt 0 -or $ever -le $eid -or $eavail -le $ever) {
            throw "Explicit-targeting columns invalid. See $log"
        }

        for ($j = $explicitHeader + 1; $j -lt $lines.Count; $j++) {
            $line = $lines[$j]

            if (-not $line.Trim() -or $line -match '^[-\s]+$') {
                continue
            }

            if ($line -match '^\s*\d+ upgrades? available|^The following|^No |^\s*\d+\s+package\(s\) have pins') {
                break
            }

            $padded = $line.PadRight([Math]::Max(250, $esource + 20))
            $name = $padded.Substring(0, $eid).Trim()
            $id = $padded.Substring($eid, $ever - $eid).Trim()
            $current = $padded.Substring($ever, $eavail - $ever).Trim()

            $target = if ($esource -gt $eavail) {
                $padded.Substring($eavail, $esource - $eavail).Trim()
            } else {
                $padded.Substring($eavail).Trim()
            }

            if ($name -and $id -match '^[\w][\w.+-]+$' -and $current -and $target) {
                $explicitCount++
            } else {
                throw "Unparsable explicit-targeting row. See $log"
            }
        }
    }

    $expected = [regex]::Match(
        $t,
        '(?m)^\s*(\d+) upgrades? available\.\s*$'
    )

    if ($expected.Success) {
        $reported = [int]$expected.Groups[1].Value
        $parsed = $items.Count + $explicitCount

        if ($parsed -ne $reported) {
            throw "Parsed $parsed of $reported WinGet updates. See $log"
        }
    }

    Write-Log "WinGet: $($items.Count) automatic upgrades, $explicitCount explicitly targeted upgrades."
    if ($r.Code -ne 0) { throw "WinGet list failed ($($r.Code)). See $log" }
    return @($items)
}
function Test-VisualStudioInstallerTarget($Package) {
    if ($Package.Id -cne 'Microsoft.VisualStudio.Installer' -or $Package.Target -cnotmatch '^\d+\.\d+\.\d+\.\d+$') { return $false }
    # WinGet can retain an older uninstall entry after Visual Studio updates its installer.
    try {
        $folder = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio\Installer'
        $version = $null
        foreach ($name in 'setup.exe','vs_installer.exe') {
            $path = Join-Path $folder $name
            $file = (Get-Item -LiteralPath $path -ErrorAction Stop).VersionInfo
            if ($file.OriginalFilename -ine $name -or $file.ProductName -cne 'Visual Studio' -or
                $file.FileVersion -notmatch '^\d+\.\d+\.\d+\.\d+$' -or [version]$file.FileVersion -lt [version]$Package.Target -or
                ($version -and $version -ne $file.FileVersion)) { return $false }
            $signature = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.GetNameInfo('SimpleName',$false) -cne 'Microsoft Corporation') { return $false }
            $version = $file.FileVersion
        }
        Write-Log "Verified Microsoft.VisualStudio.Installer: signed binaries=$version target=$($Package.Target)"
        return $true
    } catch {
        Write-Log "Visual Studio Installer verification unavailable: $($_.Exception.Message)"
        return $false
    }
}

function Get-ManagedUpgrades {
    # Docker Desktop is permanently excluded from automatic WinGet maintenance.
    # This filter is applied to both the pre-install and post-install scans.
    $all = @(Get-Upgrades)
    $excluded = @($all | Where-Object {
        [string]$_.Id -ieq 'Docker.DockerDesktop'
    })

    if ($excluded.Count -gt 0) {
        foreach ($package in $excluded) {
            Write-Log "Excluded by permanent policy: $($package.Id) ($($package.Current) -> $($package.Target))"
        }
    } else {
        Write-Log 'Permanent exclusion enforced: Docker.DockerDesktop'
    }

    return @($all | Where-Object {
        [string]$_.Id -ine 'Docker.DockerDesktop' -and -not (Test-VisualStudioInstallerTarget $_)
    })
}

function Format-Items([array]$Items,[int]$Max=15) {
    if (-not $Items.Count) { return 'None' }
    $lines = foreach ($p in ($Items | Select-Object -First $Max)) {
        $name = ([string]$p.Name) -replace '[`*_~|>]', ''
        "• **$name**`n  ``$($p.Current)`` → ``$($p.Target)``"
    }
    $joined = $lines -join "`n"
    if ($Items.Count -gt $Max) { $joined += "`n... and $($Items.Count-$Max) more (see local log)" }
    if ($joined.Length -gt 3900) { $joined = $joined.Substring(0,3880) + "`n... (see local log)" }
    return $joined
}

function Test-WinGetInstalledTarget($Package) {
    $r = Invoke-Winget -Arguments @('list','--id',[string]$Package.Id,'--exact','--accept-source-agreements','--disable-interactivity')
    if ($r.Code -ne 0) { return $false }
    $t = [regex]::Replace($r.Text, '\x1B\[[0-9;]*[A-Za-z]', '')
    # Require a unique exact ID row. Only the package-specific checks below may resolve a mismatch.
    $pattern = '(?m)^.+?\s+' + [regex]::Escape([string]$Package.Id) + '\s+(\S+)(?:\s|$)'
    $rows = [regex]::Matches($t,$pattern)
    if ($rows.Count -ne 1) { return $false }
    $installed = $rows[0].Groups[1].Value
    Write-Log "Verification $($Package.Id): installed=$installed target=$($Package.Target)"
    if ($installed -ceq [string]$Package.Target -or (Test-VisualStudioInstallerTarget $Package)) { return $true }
    # 7-Zip registers 26.07 as 26.07.00.0 in Windows.
    if ($Package.Id -ceq '7zip.7zip' -and $Package.Target -cmatch '^[0-9]+[.][0-9]{2}$') {
        return $installed -ceq "$($Package.Target).00.0"
    }
    # WinGet lists PowerToys with an extra zero revision after installation.
    return ($Package.Id -ceq 'Microsoft.PowerToys' -and $Package.Target -cmatch '^\d+\.\d+\.\d+$' -and
            $installed -ceq "$($Package.Target).0")
}
# FanControl post-update recovery V1. Never terminate a running GUI or service.
function Restore-FanControlAfterUpdate {
    $taskName = 'StartFanControl'
    $exe = 'C:\Program Files (x86)\FanControl\FanControl.exe'
    $serviceExe = 'C:\Program Files (x86)\FanControl\'
    $lastLaunch = [datetime]::MinValue
    $healthySince = $null
    $launchCount = 0
    $deadline = (Get-Date).AddSeconds(90)
    do {
        try {
            $services = @(Get-CimInstance Win32_Service | Where-Object {
                ($_.Name -eq 'FanControl' -or $_.DisplayName -eq 'FanControl Service' -or $_.Name -eq 'FanControl.Service') -and
                ([string]$_.PathName).TrimStart('"').StartsWith($serviceExe,[StringComparison]::OrdinalIgnoreCase)
            })
            if ($services.Count -ne 1) { throw "Expected one FanControl service, found $($services.Count)" }
            $service = Get-Service -Name $services[0].Name -ErrorAction Stop
            if ($service.Status -eq 'Stopped') {
                Write-Log "FanControl recovery: starting service $($service.Name)"
                Start-Service -Name $service.Name -ErrorAction Stop
            }
            $service.Refresh()
            $gui = @(Get-Process -Name FanControl -ErrorAction SilentlyContinue | Where-Object {
                $_.SessionId -gt 0 -and $_.Path -ieq $exe
            })
            if ($gui.Count -eq 0) {
                $healthySince = $null
                $task = Get-ScheduledTask -TaskName $taskName -TaskPath '\HomeLab\System\Hardware\' -ErrorAction Stop
                if ($task.State -eq 'Disabled') { throw 'FanControl startup task is disabled' }
                $actions = @($task.Actions)
                if ($actions.Count -ne 1 -or ([string]$actions[0].Execute).Trim('"') -ine $exe) {
                    throw 'FanControl startup task executable does not match expected path'
                }
                if ($task.State -ne 'Running' -and $launchCount -lt 3 -and ((Get-Date)-$lastLaunch).TotalSeconds -ge 15) {
                    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'FanControl executable missing' }
                    $lastLaunch = Get-Date
                    $launchCount++
                    Write-Log "FanControl recovery: launching startup task (attempt $launchCount)"
                    Start-ScheduledTask -TaskName $taskName -TaskPath '\HomeLab\System\Hardware\' -ErrorAction Stop
                }
            } elseif ($gui.Count -eq 1 -and $gui[0].Responding -and $service.Status -eq 'Running') {
                if ($null -eq $healthySince) { $healthySince = Get-Date }
                if (((Get-Date)-$healthySince).TotalSeconds -ge 5) {
                    Write-Log "FanControl recovery verified: GUI PID=$($gui[0].Id), service=$($service.Name), launches=$launchCount"
                    return $true
                }
            } else {
                $healthySince = $null
                Write-Log "FanControl recovery waiting: GUI count=$($gui.Count), service=$($service.Status)"
            }
        } catch {
            $healthySince = $null
            Write-Log "FanControl recovery check: $($_.Exception.Message)"
        }
        Start-Sleep -Seconds 3
    } while ((Get-Date) -lt $deadline)
    Write-Log 'FanControl recovery FAILED: GUI/service health not verified within recovery window'
    return $false
}

function Get-WinGetPackageClassification {
    param(
        [long]$Code,
        [bool]$Pending,
        [string]$Output = ''
    )
    # 0x8A150109: installation complete, reboot to finish.
    # 0x8A15010B: reboot initiated to finish.
    # 0x8A15010A: reboot BEFORE retrying, not a successful installation.
    $successRebootCodes = @(-1978334967L, -1978334965L, 3010L, 1641L)
    if ($Code -in $successRebootCodes) { return 'RestartRequired' }
    if ($Code -ne 0) { return 'Failed' }

    $negativeReboot = $Output -match '(?i)restart.*(?:before|then).*?(?:try|install|retry)|installation failed.*restart'
    $positiveReboot = $Output -match '(?i)(?:restart|reboot)\s+(?:your\s+)?(?:computer|pc|windows)?\s*(?:is\s+)?(?:required|needed|to\s+finish|to\s+complete)|(?:restart|reboot)\s+required\s+to\s+(?:finish|complete)|restart initiated'
    if ($positiveReboot -and -not $negativeReboot) { return 'RestartRequired' }
    if (-not $Pending) { return 'Completed' }
    return 'Unverified'
}

try {
    Write-Log "Starting $Mode"
    if ($Mode -eq 'GPG') {
        $file = Join-Path $env:USERPROFILE '.custom\gpg-startup.ps1'
        if (-not (Test-Path -LiteralPath $file)) { throw "GPG startup script missing: $file" }
        $output = & pwsh.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $file 2>&1 | Out-String -Width 240
        Write-Log $output
        if ($LASTEXITCODE -ne 0) { throw "GPG script exited with code $LASTEXITCODE. $($output.Trim() | Select-Object -First 1)" }
        Write-Log 'GPG startup completed successfully'
        Send-Discord 'GPG Agent | Successful' "**GPG startup completed successfully.**`nThe GPG agent initialization script returned exit code ``0``." 5763719 @(
            (Field 'Status' 'Agent ready'), (Field 'Time' (Get-Date -Format 'yyyy-MM-dd HH:mm'))
        )
    } else {
        $source = Invoke-Winget -Arguments @('source','update','--disable-interactivity')
        if ($source.Code -ne 0) { throw "WinGet source update failed (exit $($source.Code)). See $log" }
        $before = @(Get-ManagedUpgrades)
        if ($before.Count -eq 0) { Write-Log 'No upgrades available, no Discord message sent'; exit 0 }
        Send-Discord 'Windows Updates | Detected' "**$($before.Count) updates available**`nAutomatic installation has started.`n`n$(Format-Items $before)" 3447003 @(
            (Field 'Status' 'Installing' $true), (Field 'Started' (Get-Date -Format 'yyyy-MM-dd HH:mm') $true)
        )
        # WinGet per-package classification v2
        $results = @()
        foreach ($package in $before) {
            if ([string]$package.Id -ieq 'Docker.DockerDesktop') {
                Write-Log 'SAFETY BLOCK: Docker Desktop reached the package loop and will not be upgraded.'
                continue
            }
            Write-Log "Upgrading $($package.Id)"
            $fanRecovery = 'Not applicable'
            try {
                $attempt = Invoke-Winget -Arguments @(
                    'upgrade', '--id', [string]$package.Id, '--exact',
                    '--silent', '--disable-interactivity',
                    '--accept-source-agreements', '--accept-package-agreements'
                )
            } finally {
                if ([string]$package.Id -ieq 'Rem0o.FanControl') {
                    $fanRecovery = if (Restore-FanControlAfterUpdate) { 'Verified' } else { 'Failed' }
                }
            }
            $outputParts = @()
            foreach ($property in @('Text','Output','StdOut','StdErr','Message')) {
                if ($attempt.PSObject.Properties[$property]) {
                    $value = [string]$attempt.$property
                    if ($value) { $outputParts += $value }
                }
            }
            $results += [pscustomobject]@{
                Name = [string]$package.Name
                Id = [string]$package.Id
                Current = [string]$package.Current
                Target = [string]$package.Target
                Code = [long]$attempt.Code
                Output = ($outputParts -join "`n")
                FanControlRecovery = $fanRecovery
            }
            Write-Log "Package $($package.Id) exit=$($attempt.Code)"
        }

        $completed = @()
        $restartRequired = @()
        $failed = @()
        $unverified = @()
        foreach ($result in $results) {
            $classification = Get-WinGetPackageClassification -Code $result.Code -Pending $true -Output $result.Output
            if ($result.FanControlRecovery -eq 'Failed' -and $classification -ne 'Failed') {
                $classification = 'Unverified'
            }
            switch ($classification) {
                'RestartRequired' { $restartRequired += $result }
                'Failed' { $failed += $result }
                default { $unverified += $result }
            }
        }
        # Retry verification only, never reinstall. Shared delays avoid multiplying
        # wait time by the number of packages.
        foreach ($delay in @(0,10,20,40,60)) {
            if (-not $unverified.Count) { break }
            if ($delay) { Start-Sleep -Seconds $delay }
            $pendingVerification = @()
            foreach ($result in $unverified) {
                $verified = $false
                try { $verified = Test-WinGetInstalledTarget $result }
                catch { Write-Log "Verification exception for $($result.Id): $($_.Exception.Message)" }
                if ($verified -and $result.FanControlRecovery -ne 'Failed') { $completed += $result }
                else { $pendingVerification += $result }
            }
            $unverified = @($pendingVerification)
        }
        foreach ($result in $unverified) { Write-Log "Package $($result.Id): installation exit zero, verification unconfirmed" }

        $elapsed = [math]::Round(((Get-Date) - $script:begin).TotalMinutes, 1)
        # WinGet Discord presentation v3
        $totalPackages = $results.Count
        if ($totalPackages -eq 0) {
            throw 'No package results available for Discord classification.'
        }
        if ($failed.Count -eq $totalPackages) {
            $status = 'Failed'
            $color = 15548997
        } elseif ($restartRequired.Count -eq $totalPackages) {
            $status = 'Restart Required'
            $color = 3447003
        } elseif ($completed.Count -eq $totalPackages) {
            $status = 'Successful'
            $color = 5763719
        } else {
            $status = 'Needs Attention'
            $color = 16753920
        }
        $description = "**$($completed.Count) completed** | **$($restartRequired.Count) restart required** | **$($failed.Count) failed** | **$($unverified.Count) unverified**`n`n"
        if ($completed.Count) {
            $description += "**Completed updates**`n$(Format-Items $completed 10)`n`n"
        }
        if ($restartRequired.Count) {
            $description += "**Successfully installed, restart required**`n$(Format-Items $restartRequired 10)`n`n"
            $description += "Restart Windows to finish applying the packages listed above.`n`n"
        }
        if ($failed.Count) {
            $description += "**Installation failures**`n$(Format-Items $failed 10)`n`n"
        }
        if ($unverified.Count) {
            $description += "**Installed version or application recovery not verified**`n$(Format-Items $unverified 10)`n`n"
        }
        $fanResult = @($results | Where-Object Id -eq 'Rem0o.FanControl')
        if ($fanResult.Count) {
            $description += "**FanControl recovery:** $($fanResult[0].FanControlRecovery)`n`n"
        }
        $description += 'Completed updates require installer success, exact installed target version verification and FanControl recovery where applicable.'
        if ($description.Length -gt 4000) { $description = $description.Substring(0, 3980) + '...' }

        $exitSummary = ($results | ForEach-Object { "$($_.Id)=$($_.Code)" }) -join ', '
        if ($exitSummary.Length -gt 900) { $exitSummary = $exitSummary.Substring(0, 897) + '...' }
        $tick = [char]96
        $exitSummary = "$tick$exitSummary$tick"
        Send-Discord "Windows Updates | $status" $description $color @(
            (Field 'Elapsed' "$elapsed minutes"),
            (Field 'Completed' "$($completed.Count)"),
            (Field 'Restart required' "$($restartRequired.Count)"),
            (Field 'Remaining failures' "$($failed.Count)"),
            (Field 'Unverified' "$($unverified.Count)"),
            (Field 'Package exit codes' $exitSummary)
        )
        if ($failed.Count -gt 0) {
            Write-Log "Upgrade failures: $($failed.Count)"
            exit 1
        }
        if ($unverified.Count -gt 0) {
            Write-Log "Verification incomplete: $($unverified.Count)"
            exit 2
        }
        if ($restartRequired.Count -gt 0) {
            Write-Log "Successfully installed with restart required: $($restartRequired.Count)"
        }
    }
    exit 0
} catch {
    $message = $_.Exception.Message
    Write-Log "ERROR: $message"
    try {
        Send-Discord "$Mode | Failed" "**Task:** $Mode`n**Error:** $($message.Substring(0,[Math]::Min($message.Length,1800)))`n**Time:** $(Get-Date -Format 'yyyy-MM-dd HH:mm')`n`nSee local maintenance logs for details." 15548997
    } catch { Write-Log "Could not deliver failure webhook: $($_.Exception.Message)" }
    exit 1
}
