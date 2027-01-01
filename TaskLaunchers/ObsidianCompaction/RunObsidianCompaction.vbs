' Summary: Launch vault compression.
' Description: Run the adjacent PowerShell script hidden and wait for completion.
' Name: RunObsidianCompaction.vbs
' Component: Obsidian
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\Applications\Obsidian\CompactVault
' Dependencies: WScript, Python 3.13 and Windows PowerShell
' Permissions: Vault owner
' Inputs: Compress-ObsidianVault.ps1
' Outputs: Child exit status
' Logging: Task Scheduler history
' ExitCodes: Forwards PowerShell status
' SideEffects: May compress vault files
' Recovery: Run the child script interactively to diagnose failures
' Parameters: None
' Example: wscript RunObsidianCompaction.vbs
Option Explicit

Dim shell, files, script, command
Set shell = CreateObject("WScript.Shell")
Set files = CreateObject("Scripting.FileSystemObject")
script = files.BuildPath(files.GetParentFolderName(WScript.ScriptFullName), "Compress-ObsidianVault.ps1")
command = """" & shell.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe" & _
    """ -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File """ & script & """"
WScript.Quit shell.Run("""C:\Program Files\Python313\pythonw.exe"" -I -S -B -c ""import sys,subprocess as s;sys.exit(s.call(sys.argv[1:],creationflags=s.CREATE_NO_WINDOW))"" " & command, 0, True)
