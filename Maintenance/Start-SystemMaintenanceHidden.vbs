' Summary: Run the maintenance worker in the requested mode.
' Description: Run the maintenance worker in the requested mode. The expected result is maintenance worker process.
' Name: Start-SystemMaintenanceHidden.vbs
' Component: Maintenance
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\System\Maintenance\InstallUpdates
' Parameters: Mode
' Dependencies: PowerShell and MaintenanceWorker.ps1
' Permissions: Configured task principal
' Inputs: PowerShell and MaintenanceWorker.ps1 and caller environment
' Outputs: Maintenance worker process
' Logging: Task Scheduler history and worker output
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Maintenance worker process
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect Start-SystemMaintenanceHidden.vbs before use through \HomeLab\System\Maintenance\InstallUpdates.
Option Explicit
Dim fs, worker
Set fs = CreateObject("Scripting.FileSystemObject")
worker = fs.BuildPath(fs.GetParentFolderName(WScript.ScriptFullName), "MaintenanceWorker.ps1")
Dim shell, mode, command
Set shell = CreateObject("WScript.Shell")
If WScript.Arguments.Count <> 1 Then WScript.Quit 2
mode = WScript.Arguments(0)
If mode <> "GPG" And mode <> "Updates" And mode <> "TestUpdates" Then WScript.Quit 2
command = """C:\Program Files\PowerShell\7\pwsh.exe"" -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & worker & """ -Mode " & mode
WScript.Quit shell.Run("""C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & command, 0, True)
