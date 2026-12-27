' Summary: Display the Windows shutdown choices.
' Description: Display the Windows shutdown choices. The expected result is interactive shutdown dialog.
' Name: ShowWindowsShutdownDialog.vbs
' Component: Uptime
' Maintainer: HomeLab
' Execution: Manual
' Trigger: User request
' Parameters: None
' Dependencies: Windows Shell
' Permissions: Current Windows user
' Inputs: Windows Shell and caller environment
' Outputs: Interactive shutdown dialog
' Logging: Host output and errors
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Interactive shutdown dialog
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect ShowWindowsShutdownDialog.vbs before use through User request.
On Error Resume Next
Set shell = CreateObject("Shell.Application")
shell.ShutdownWindows
Set shell = Nothing
