' Summary: Launch vault compression.
' Description: Run the adjacent PowerShell script hidden and wait for completion.
' Name: RunObsidianCompaction.vbs
' Component: Obsidian
' Maintainer: HomeLab
' Execution: Scheduled
' Trigger: \HomeLab\Applications\Obsidian\CompactVault
' Dependencies: WScript and Windows PowerShell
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
WScript.Quit shell.Run(command, 0, True)
