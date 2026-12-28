' Summary: Launch the lighting monitor from its application folder.
' Description: Launch the lighting monitor from its application folder. The expected result is display monitor process.
' Name: OpenRGBController.vbs
' Component: TaskLaunchers
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\System\Hardware\StartOpenRGB
' Parameters: None
' Dependencies: Python and PowerShell
' Permissions: Configured task principal
' Inputs: Python and PowerShell and caller environment
' Outputs: Display monitor process
' Logging: Task Scheduler history and worker output
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Display monitor process
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect OpenRGBController.vbs before use through \HomeLab\System\Hardware\StartOpenRGB.
Set sh = CreateObject("WScript.Shell")
sh.CurrentDirectory = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%\OpenRGB-Controller")
sh.Run """C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & """C:\Program Files\PowerShell\7\pwsh.exe"" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName) & "\..\OpenRGB\MonitorOpenRGBDisplay.ps1""", 0, True
