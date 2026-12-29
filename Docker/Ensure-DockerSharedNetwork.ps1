param([switch]$Audit)

# WUD-MANAGED-INTERLOCK-V1
$__wudGuardHandle = $null
try {
    $__wudGuardHandle = [IO.File]::Open('D:\Docker\Maintenance\WUD-Custom-Updates\managed-update.lock','OpenOrCreate','ReadWrite','None')
} catch [IO.IOException] {
    $deferredMessage = 'DEFERRED: managed Docker operation owns recovery lock'
    try {
        $logLine = '{0} | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $deferredMessage
        Add-Content -LiteralPath 'D:\Docker\NetworkGuard\network.log' -Value $logLine -Encoding utf8 -ErrorAction Stop
    }
    catch {
        throw "Could not persist Network Guard deferral: $($_.Exception.Message)"
    }
    Write-Output $deferredMessage
    return
}
try {
$ErrorActionPreference = 'Stop'
$network = 'homelab-network'
$log = 'D:\Docker\NetworkGuard\network.log'

# NETWORK-GUARD-ALLOWLIST-V2
$approved = @(
    'local-prowlarr'
    'wud'
    'kavita'
    'photoprism'
    'photoprism-mariadb'
    'databases-redis-1'
    'wud-test-discord-watcher'
    'databases-postgres-1'
    'local-sonarr'
    'seerr'
    'nextcloud-aio-imaginary'
    'awac-gateway'
    'local-uptime-kuma'
    'private-coredns'
    # AWAC: private Whisper worker is not a shared-network member
    'local-audiobookshelf'
    'nextcloud-aio-notify-push'
    'local-radarr'
    'local-lidarr'
    'local-whispersubs-chunk-proxy'
    'nextcloud-aio-collabora'
    'qbittorrent'
    'nextcloud-aio-database'
    'nextcloud-aio-nextcloud'
    'local-nginx-proxy-manager'
    'dockge'
    'local-interactsh'
    'nextcloud-aio-apache'
    'ollama-cpu'
    'nextcloud-aio-redis'
    'flaresolverr'
    'open-webui'
    'nextcloud-aio-mastercontainer'
)

New-Item -ItemType Directory -Path (Split-Path $log) -Force | Out-Null

function Write-Log([string]$message) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $message"
    Add-Content -LiteralPath $log -Value $line
    Write-Host $line
}

function Confirm-AwacRelayProjection($gateway) {
    $baseImage='sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016'
    $immutableImage='sha256:1fbcccfd4084289ce1aec80a306f18bbb233797bf5f21a80548c6cac4b60f048'
    $labels=$gateway.Config.Labels
    if ($gateway.Name -cne '/awac-gateway' -or $gateway.State.Running -ne $true -or
        $labels['com.docker.compose.project'] -cne 'local-ai' -or $labels['com.docker.compose.service'] -cne 'awac-gateway') {
        throw 'AWAC relay ownership or running identity changed'
    }
    if ($gateway.HostConfig.ReadonlyRootfs -ne $true -or $gateway.HostConfig.Privileged -ne $false -or
        (@($gateway.HostConfig.CapDrop) -join ',') -cne 'ALL' -or
        (@($gateway.HostConfig.SecurityOpt) -join ',') -cne 'no-new-privileges:true') {
        throw 'AWAC relay container security options changed'
    }
    $ports=$gateway.HostConfig.PortBindings
    if ($ports.Count -ne 2) { throw 'AWAC relay published ports changed' }
    foreach ($port in @('11434','11435')) {
        $binding=@($ports["$port/tcp"])
        if ($binding.Count -ne 1 -or $binding[0].HostIp -ne '127.0.0.1' -or $binding[0].HostPort -ne $port) { throw 'AWAC relay binding is not loopback-only' }
    }
    if ($gateway.HostConfig.DeviceRequests -or $gateway.HostConfig.Devices) { throw 'AWAC network relay has unexpected device access' }
    $mounts=@{}
    foreach ($mount in $gateway.Mounts) {
        if ($mounts.ContainsKey($mount.Destination) -or $mount.RW -ne $false) { throw 'AWAC relay mount policy changed' }
        $mounts[$mount.Destination]=$mount
    }
    $key=$mounts['/run/awac-key']
    if ($key.Type -cne 'bind' -or $key.Source.Replace('\','/') -ine 'D:/Docker/Maintenance/AWAC-Docker-20261129-022252-666/key.bin') {
        throw 'AWAC relay key mount identity changed'
    }
    $command=@($gateway.Config.Cmd) -join ' '
    $rollbackCommand='python /awac/production_gateway.py'
    $nativeCommand="$rollbackCommand --native-port 11437 --native-key-file /run/native-relay/key"
    if ($gateway.Image -cin @($immutableImage,'sha256:b4b6fcdd11bf7b9cd9c745908f0c235d5eb34af1372b97a5877f0c696005426c','sha256:b9ee5cd142d5417814c780de00faf25e9e794078a7dd1ba072cc4783a4f08e20')) {
        if ($command -cne $nativeCommand -or $mounts.Count -ne 2) { throw 'Immutable AWAC relay projection changed' }
    } elseif ($gateway.Image -ceq $baseImage) {
        $runtime=$mounts['/awac']
        $source=if ($command -ceq $nativeCommand) {'D:/Docker/Maintenance/AWAC-Native-Relay-20261206/runtime'}
                elseif ($command -ceq $rollbackCommand) {'D:/Docker/Maintenance/AWAC-Docker-20261129-022252-666/runtime'}
        $count=if ($command -ceq $nativeCommand) {3} else {2}
        if (-not $source -or $mounts.Count -ne $count -or $runtime.Type -cne 'bind' -or $runtime.Source.Replace('\','/') -ine $source) {
            throw 'AWAC relay source or rollback projection changed'
        }
    } else { throw 'AWAC relay image is not approved' }
    if ($command -ceq $nativeCommand) {
        $nativeKey=$mounts['/run/native-relay']
        if ($nativeKey.Type -cne 'volume' -or $nativeKey.Name -cne 'awac-native-relay-key-v1') {
            throw 'AWAC native relay volume identity changed'
        }
    }
}

function Invoke-DockerBounded {
    param(
        [string[]]$Arguments,
        [int]$Timeout = 15
    )

    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = (Get-Command docker.exe -ErrorAction Stop).Source
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    foreach ($arg in (@('--context','desktop-linux') + $Arguments)) {
        $psi.ArgumentList.Add($arg)
    }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi

    try {
        $null = $process.Start()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        if (-not $process.WaitForExit($Timeout * 1000)) {
            try { $process.Kill($true) } catch {}
            throw "Docker command exceeded ${Timeout}s"
        }

        $output = $stdout.GetAwaiter().GetResult()
        $errorText = $stderr.GetAwaiter().GetResult()

        if ($process.ExitCode -ne 0) {
            throw "Docker command failed: $errorText"
        }

        return $output.Trim()
    }
    finally {
        $process.Dispose()
    }
}


try {
    $ready = $false
    $deadline = (Get-Date).AddMinutes(7)

    do {
        try {
            $null = Invoke-DockerBounded `
                -Arguments @('info','--format','{{.ServerVersion}}')

            $ready = $true
            break
        }
        catch {
            Write-Log 'WAIT: Docker Engine not ready'

            if ($Audit) { throw }

            Start-Sleep -Seconds 5
        }
    } while ((Get-Date) -lt $deadline)

    if (-not $ready) {
        throw 'Docker startup deadline exceeded'
    }

    # The outer WUD interlock handle is the single exclusive lock held for the full worker run.

    $null = Invoke-DockerBounded `
        -Arguments @('network','inspect',$network)

    $running = @(
        (Invoke-DockerBounded -Arguments @(
            'ps','--format','{{.Names}}'
        )) -split '\r?\n' |
        Where-Object { $_ }
    )

    $members = @(
        (Invoke-DockerBounded -Arguments @(
            'network','inspect',$network,
            '--format','{{range .Containers}}{{println .Name}}{{end}}'
        )) -split '\r?\n' |
        Where-Object { $_ }
    )

    # AWAC: never reconnect the private backend or gateway opportunistically.
    $awacIssues = @()
    if ('ollama' -in $members) { $awacIssues += 'AWAC backend exposed on shared network' }
    if ('ollama' -notin $running) { $awacIssues += 'AWAC backend not running' }
    if ('ollama' -in $running) {
        try {
            $backendNetworks = (Invoke-DockerBounded -Arguments @('inspect','ollama','--format','{{json .NetworkSettings.Networks}}')) | ConvertFrom-Json -AsHashtable
            if ($backendNetworks.Count -ne 1 -or -not $backendNetworks.Contains('awac-ollama-private')) { $awacIssues += 'AWAC backend network drift' }
        } catch { $awacIssues += 'AWAC backend inspection failed' }
    }
    if ('awac-gateway' -notin $running) { $awacIssues += 'AWAC gateway not running' }
    else {
        try {
            $gateway = (Invoke-DockerBounded -Arguments @('inspect','--type','container','awac-gateway','--format','{{json .}}')) | ConvertFrom-Json -AsHashtable
            Confirm-AwacRelayProjection $gateway
            $gatewayNetworks = $gateway.NetworkSettings.Networks
            if ($gatewayNetworks.Count -ne 2 -or -not $gatewayNetworks.Contains('awac-ollama-private') -or -not $gatewayNetworks.Contains($network)) { $awacIssues += 'AWAC gateway network drift' }
            elseif ((@($gatewayNetworks[$network].Aliases | Sort-Object -Unique) -join ',') -cne 'awac-gateway,local-ollama,ollama' -or
                    (@($gatewayNetworks['awac-ollama-private'].Aliases | Sort-Object -Unique) -join ',') -cne 'awac-gateway') {
                $awacIssues += 'AWAC gateway alias drift'
            }
        } catch { $awacIssues += 'AWAC gateway inspection or projection verification failed' }
    }

    if ('local-whispersubs-gpu-worker' -in $members) { $awacIssues += 'Whisper worker exposed on shared network' }
    if ('local-whispersubs-gpu-worker' -in $running) {
        try {
            $wn = (Invoke-DockerBounded -Arguments @('inspect','local-whispersubs-gpu-worker','--format','{{json .NetworkSettings.Networks}}')) | ConvertFrom-Json -AsHashtable
            if ($wn.Count -ne 1 -or -not $wn.Contains('awac-whisper-private')) { $awacIssues += 'Whisper worker network drift' }
        } catch { $awacIssues += 'Whisper worker inspection failed' }
    }
    if ('local-whispersubs-chunk-proxy' -notin $running) { $awacIssues += 'Whisper proxy not running' }
    else {
        try {
            $pn = (Invoke-DockerBounded -Arguments @('inspect','local-whispersubs-chunk-proxy','--format','{{json .NetworkSettings.Networks}}')) | ConvertFrom-Json -AsHashtable
            if ($pn.Count -ne 2 -or -not $pn.Contains('awac-whisper-private') -or -not $pn.Contains($network)) { $awacIssues += 'Whisper proxy network drift' }
        } catch { $awacIssues += 'Whisper proxy inspection failed' }
    }

    # Compose manages these attachments. Never reconnect them by name.
    foreach ($project in 'dashboarr','pocketrisu') {
        $name=if ($project -eq 'dashboarr') {'dashboarr-backend'} else {'local-pocketrisu'}
        if ($name -notin $members) {continue}
        $labels=(Invoke-DockerBounded -Arguments @('inspect','--type','container',$name,'--format','{{json .Config.Labels}}')) | ConvertFrom-Json -AsHashtable
        $service=if ($project -eq 'dashboarr') {$name} else {$project}
        $composeFiles = $labels['com.docker.compose.project.config_files'] -split ','
        $validFiles = $composeFiles.Count -eq 1
        if ($project -ceq 'pocketrisu' -and $composeFiles.Count -eq 2 -and
            $composeFiles[1] -imatch '\AD:\\Docker\\Maintenance\\WUD-Custom-Updates\\managed-receipts\\manual-[a-f0-9]{32}\\candidate\.json\z') {
            $receiptPath = Join-Path (Split-Path $composeFiles[1]) 'receipt.json'
            $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
            $validFiles = $receipt.Container -ceq 'local-pocketrisu' -and $receipt.Status -ceq 'Healthy'
        }
        if ($labels['com.docker.compose.project'] -ceq $project -and
            $labels['com.docker.compose.service'] -ceq $service -and
            $validFiles -and $composeFiles[0] -ieq "D:\Docker\Compose\$project\compose.yaml") {
            $approved += $name
        }
    }

    $pending = @(
        $running | Where-Object {
            $_ -notin @('awac-gateway','local-whispersubs-gpu-worker','local-whispersubs-chunk-proxy') -and $_ -in $approved -and $_ -notin $members
        }
    )

    $excluded = @(
        $running | Where-Object { $_ -notin $approved }
    )

    $unexpected = @(
        $members | Where-Object { $_ -notin $approved }
    )

    Write-Log "Approved=$($approved.Count) Members=$($members.Count) Missing=$($pending.Count)"

    foreach ($name in $excluded) {
        Write-Log "EXCLUDED: $name"
    }

    foreach ($name in $unexpected) {
        Write-Log "UNEXPECTED MEMBER: $name (not disconnected)"
    }

    foreach ($name in $pending) {
        if ($Audit) {
            Write-Log "AUDIT: Would connect $name"
            continue
        }

        $null = Invoke-DockerBounded -Arguments @(
            'network','connect','--alias',$name,$network,$name
        )

        $json = Invoke-DockerBounded -Arguments @(
            'inspect',$name,'--format',
            '{{json .NetworkSettings.Networks}}'
        )

        $networks = $json | ConvertFrom-Json -AsHashtable

        if (-not $networks.Contains($network)) {
            throw "Network attachment verification failed: $name"
        }

        Write-Log "VERIFIED: Connected $name"
    }

    if ($awacIssues.Count) { throw "AWAC network checks failed: $($awacIssues -join ', ')" }
    if ($unexpected.Count) {
        throw "Unexpected members on ${network}: $($unexpected -join ', ')"
    }

    Write-Log "PASS: Network Guard completed (Audit=$Audit)"
}
catch {
    Write-Log "ERROR: Network Guard [$network] $($_.Exception.Message)"
    exit 1
}
} finally {
    if ($null -ne $__wudGuardHandle) { $__wudGuardHandle.Dispose() }
}

