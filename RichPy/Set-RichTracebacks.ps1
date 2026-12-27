<#
.SYNOPSIS
Configure Python traceback formatting.
.DESCRIPTION
Write PythonGlobal\sitecustomize.py, prepend its directory to the user and process PYTHONPATH, then trigger a test exception. Rich output includes local variables.
.EXAMPLE
Get-Help .\Set-RichTracebacks.ps1 -Full
.NOTES
Name: Set-RichTracebacks.ps1
Component: RichPy
Maintainer: HomeLab
Execution: Manual
Trigger: Manual setup through RichPy_Setup.ps1 or direct invocation
Parameters: None
Dependencies: Python and Rich
Permissions: Current Windows user
Inputs: Python and Rich and caller environment
Outputs: User sitecustomize.py and environment settings
Logging: Host output and errors
ExitCodes: The final Python test intentionally raises an exception. Inspect the traceback and PYTHONPATH to verify setup.
SideEffects: User sitecustomize.py and environment settings
Recovery: Inspect the last run and restore the previous script before retrying.
#>
# Use rich globally for python so that it always uses rich for exceptions,
# This script initialises this and is intended to be run once
# This script assumes you already installed the other powershell QoL mentioned above

$dir = "$env:LOCALAPPDATA\PythonGlobal"

# Create directory
New-Item -ItemType Directory -Force -Path $dir | Out-Null

# Create sitecustomize.py
@'
try:
    from rich.traceback import install

    install(
        show_locals=True,
        width=160,
        extra_lines=5,
        max_frames=100,
        theme="monokai",
        word_wrap=True,
    )
except ImportError:
    pass
'@ | Set-Content "$dir\sitecustomize.py" -Encoding utf8

# Register global Python startup directory
$current = [Environment]::GetEnvironmentVariable("PYTHONPATH", "User")
$paths = @($current -split ';' | Where-Object { $_ })

if ($dir -notin $paths) {
    $paths = @($dir) + $paths
    [Environment]::SetEnvironmentVariable(
        "PYTHONPATH",
        ($paths -join ';'),
        "User"
    )
}

# Apply immediately to current terminal
$env:PYTHONPATH = ($paths -join ';')

# Test Rich traceback
python --allow -c "1/0"
