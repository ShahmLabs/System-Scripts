' Summary: Launch the shared network guard without a console.
' Description: Launch the shared network guard without a console. The expected result is network guard process.
' Name: DockerSharedNetworkGuard.vbs
' Component: TaskLaunchers
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\Docker\Networking\MaintainSharedNetwork
' Parameters: None
' Dependencies: Python and PowerShell
' Permissions: Configured task principal
' Inputs: Python and PowerShell and caller environment
' Outputs: Network guard process
' Logging: Task Scheduler history and worker output
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Network guard process
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect DockerSharedNetworkGuard.vbs before use through \HomeLab\Docker\Networking\MaintainSharedNetwork.
Set sh = CreateObject("WScript.Shell")
exitCode = sh.Run("""C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & """C:\Program Files\PowerShell\7\pwsh.exe"" -NoProfile -NonInteractive -File ""D:\Scripts\Docker\Ensure-DockerSharedNetwork.ps1""", 0, True)
WScript.Quit exitCode
