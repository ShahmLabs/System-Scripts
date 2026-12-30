param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$llvm = 'C:\Program Files\LLVM\bin'
[void][IO.Directory]::CreateDirectory($Destination)
Push-Location -LiteralPath $Destination
try {
    & "$llvm\llvm-rc.exe" /fo DocsMCP.res "$PSScriptRoot\DocsMCP.rc"
    & "$llvm\clang-cl.exe" /nologo /O2 /W3 /WX /MT /Brepro -fuse-ld=lld /FeDocsMCP.Host.exe "$PSScriptRoot\DocsMCP.c" DocsMCP.res /link /subsystem:windows shell32.lib
} finally {
    Pop-Location
}
