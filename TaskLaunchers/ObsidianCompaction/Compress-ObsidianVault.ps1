<#
.SYNOPSIS
Compress vault files near the storage limit.
.DESCRIPTION
Validate the configured vault and skip reparse points during NTFS compression.
.PARAMETER Force
Compress even below the threshold. Off by default.
.EXAMPLE
.\Compress-ObsidianVault.ps1
.NOTES
Name: Compress-ObsidianVault.ps1
Component: Obsidian
Maintainer: HomeLab
Execution: Scheduled
Trigger: \HomeLab\Applications\Obsidian\CompactVault
Dependencies: Windows PowerShell, .NET DriveInfo and compact.exe
Permissions: Vault owner with write access
Inputs: OBSIDIAN_VAULT and volume capacity
Outputs: Compressed vault files
Logging: PowerShell errors
ExitCodes: Unhandled errors fail the invocation
SideEffects: Changes NTFS compression
Recovery: Use compact /U on affected files to reverse compression
#>
param([switch] $Force)

$ErrorActionPreference = 'Stop'
$vault = [Environment]::GetEnvironmentVariable('OBSIDIAN_VAULT', 'User')
if ($vault -notin @('D:\AI\Obsidian', 'O:\Vault')) {
    throw 'OBSIDIAN_VAULT must point to the configured local vault.'
}
$root = Get-Item -LiteralPath $vault
if ($root.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'The vault root is a reparse point.'
}
if ($vault -eq 'O:\Vault') {
    $volume = [IO.DriveInfo]::new('O:\')
    if (-not $volume.IsReady -or $volume.DriveType -ne 'Fixed' -or $volume.DriveFormat -ne 'NTFS' -or
        $volume.VolumeLabel -ne 'ObsidianVault' -or $volume.TotalSize -gt 25000000000) {
        throw 'O: is not the capped Obsidian volume.'
    }
    $nearLimit = $volume.TotalFreeSpace -le 1000000000
} else {
    $bytes = (Get-ChildItem -LiteralPath $vault -Recurse -Force -File -Attributes !ReparsePoint |
        Measure-Object Length -Sum).Sum
    $nearLimit = $bytes -ge 25000000000
}
if (-not ($Force -or $nearLimit)) { return }

# Process each directory separately so compact.exe cannot follow a junction.
$dirs = [Collections.Generic.Queue[IO.DirectoryInfo]]::new()
$dirs.Enqueue($root)
while ($dirs.Count) {
    $directory = $dirs.Dequeue()
    $output = & compact.exe /C /A /Q $directory.FullName
    if ($LASTEXITCODE) { throw ($output -join [Environment]::NewLine) }
    foreach ($item in Get-ChildItem -LiteralPath $directory.FullName -Force -Attributes !ReparsePoint) {
        if ($item.PSIsContainer) {
            $dirs.Enqueue($item)
        } elseif (-not ($item.Attributes -band [IO.FileAttributes]::Compressed)) {
            $output = & compact.exe /C /A /Q $item.FullName
            if ($LASTEXITCODE) { throw ($output -join [Environment]::NewLine) }
        }
    }
}
