' Name: Launch.vbs
' Component: AI / Ollama
' Summary: Start the Ollama preload worker without a console.
' Description: Launch PowerShell asynchronously. Keep the task disabled while AWAC manages residency.
' Maintainer: HomeLab
' Execution: Windows Script Host under the signed-in user
' Trigger: \HomeLab\AI\Ollama\PreloadModel at logon when enabled
' Parameters: None
' Dependencies: WScript.Shell, PowerShell 7 and AutoLoad.ps1
' Permissions: Read and execute access to the worker and PowerShell
' Inputs: Absolute worker and executable paths
' Outputs: Hidden PowerShell process
' Logging: Task Scheduler records the launcher result only.
' ExitCodes: Does not wait for or report the worker exit code.
' SideEffects: Starts a persistent worker that can retain a model in memory.
' Recovery: Check for an existing AutoLoad.ps1 process before retrying.
' Example: Inspect the launcher with Get-Content .\Launch.vbs in PowerShell.
Dim fs, worker
Set fs = CreateObject("Scripting.FileSystemObject")
worker = fs.BuildPath(fs.GetParentFolderName(WScript.ScriptFullName), "AutoLoad.ps1")
CreateObject("WScript.Shell").Run """C:\Program Files\PowerShell\7\pwsh.exe"" -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -File """ & worker & """", 0, False
