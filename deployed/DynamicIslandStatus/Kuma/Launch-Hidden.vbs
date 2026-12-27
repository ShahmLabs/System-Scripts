' Launch the monitor publisher without a console.
' Name: Launch-Hidden
' Component: DynamicIslandStatus
' Maintainer: HomeLab
' Execution: Windows Script Host
' Trigger: PublishKumaInventory
' Parameters: None
' Dependencies: Python 3.13 and Windows PowerShell
' Permissions: Existing scheduled account
' Inputs: Publish-KumaState.ps1
' Outputs: Child exit status
' Logging: Publisher result or task history
' ExitCodes: See task result and published state
' SideEffects: Refreshes local status without changing monitored services
' Recovery: Restore the previous publisher and verify its task path
Set shell = CreateObject("WScript.Shell")
rc = shell.Run("""C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & """C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File ""C:\Program Files\HomeLab\DynamicIslandStatus\Kuma\Publish-KumaState.ps1""", 0, True)
WScript.Quit rc
