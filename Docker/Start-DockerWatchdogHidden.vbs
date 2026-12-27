' Summary: Run the Docker startup watcher without a console.
' Description: Run the Docker startup watcher without a console. The expected result is watchdog process.
' Name: Start-DockerWatchdogHidden.vbs
' Component: Docker
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\Docker\MonitorBoot
' Parameters: PowerShell and watcher paths
' Dependencies: Windows Script Host
' Permissions: Configured task principal
' Inputs: Windows Script Host and caller environment
' Outputs: Watchdog process
' Logging: Task Scheduler history and worker output
' ExitCodes: Check host status and worker diagnostics
' SideEffects: Watchdog process
' Recovery: Inspect the last run and restore the previous script before retrying.
' Example: Inspect Start-DockerWatchdogHidden.vbs before use through \HomeLab\Docker\MonitorBoot.
Set shell = CreateObject("WScript.Shell")
command = """" & WScript.Arguments(0) & """ -NoProfile -NonInteractive -ExecutionPolicy Bypass -File """ & WScript.Arguments(1) & """"
shell.Run command, 0, True
