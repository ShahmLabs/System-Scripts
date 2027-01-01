param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
$tools='C:\Program Files\LLVM\bin'
$out=[IO.Directory]::CreateDirectory($Destination).FullName
function Invoke-Compiler([string]$tool,[string[]]$options) {
    $start=[Diagnostics.ProcessStartInfo]::new((Join-Path $tools $tool))
    $start.WorkingDirectory=$out
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    foreach($arg in $options){$start.ArgumentList.Add($arg)}
    $start.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($start)
    try{$detail=$p.StandardError.ReadToEnd();$p.WaitForExit();if($p.ExitCode){throw "$tool failed with exit $($p.ExitCode) $detail"}}finally{$p.Dispose()}
}
$template=Get-Content -Raw "$PSScriptRoot\Worker.rc"
foreach($role in (Get-Content -Raw "$PSScriptRoot\Workers.json"|ConvertFrom-Json)) {
    $name=$role.name
    $python=$role.runtime -ne 'PowerShell'
    $header=if($python){'#define PYTHON_HOST L"'+$role.runtime.Replace('\','\\')+'"'}else{'#define ENGINE L"'+$name+'.exe"'}
    if($name -eq 'AWAC.Supervisor'){$header+=[Environment]::NewLine+'#define SUPERVISE_TREE'}
    [IO.File]::WriteAllText("$out\Worker.h",$header+[Environment]::NewLine)
    $options=@('/nologo','/O2','/W3','/WX','/MT','/Brepro','-fuse-ld=lld','/I.','/IC:\Program Files\Python313\include')
    $libs=@('shell32.lib')
    if($python){$libs+=@('/libpath:C:\Program Files\Python313\libs','/delayload:python313.dll','delayimp.lib','python313.lib')}
    $targets=@('Worker')
    if(!$python -and !$role.direct){$targets+='Launch'}
    foreach($target in $targets){
        $leaf=if($target -eq 'Launch'){"$name.Host.exe"}else{"$name.exe"}
        $title=if($target -eq 'Launch'){$role.title+' Launcher'}else{$role.title}
        $subsystem=if($python -or $target -eq 'Launch'){'windows'}else{'console'}
        [IO.File]::WriteAllText("$out\Worker.rc",$template.Replace('@title@',$title).Replace('@file@',$leaf))
        Invoke-Compiler 'llvm-rc.exe' @('/fo','Worker.res','Worker.rc')
        Invoke-Compiler 'clang-cl.exe' ($options+@("/Fe$leaf","$PSScriptRoot\$target.c",'Worker.res','/link',"/subsystem:$subsystem")+$libs)
    }
}
