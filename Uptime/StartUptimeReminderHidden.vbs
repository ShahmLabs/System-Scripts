' Summary: Run the uptime check without a console.
' Description: Run the uptime check without a console. The expected result is uptime reminder process.
' Name: StartUptimeReminderHidden.vbs
' Component: Uptime
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\System\Maintenance\SendRestartReminder
' Parameters: None
' Dependencies: Python and PowerShell
' Permissions: Configured task principal
' Inputs: Python and PowerShell and caller environment
' Outputs: Uptime reminder process
' Logging: Task Scheduler history and worker output
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Uptime reminder process
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect StartUptimeReminderHidden.vbs before use through \HomeLab\System\Maintenance\SendRestartReminder.
Set shell = CreateObject("WScript.Shell")
shell.Run """C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & Chr(34) & "C:\Program Files\PowerShell\7\pwsh.exe" & Chr(34) & " -NoProfile -NonInteractive -File " & Chr(34) & "D:\Scripts\Uptime\InvokeUptimeReminder.ps1" & Chr(34), 0, True
