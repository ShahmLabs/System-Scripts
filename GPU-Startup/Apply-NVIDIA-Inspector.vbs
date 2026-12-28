Option Explicit
Dim shell, fs, output, result, cmd
Set shell = CreateObject("WScript.Shell")
Set fs = CreateObject("Scripting.FileSystemObject")
If WScript.Arguments.Count <> 1 Then WScript.Quit 2
cmd = Chr(34) & "C:\Program Files\NVIDIA Inspector\nvidiaInspector.exe" & Chr(34) & " " & WScript.Arguments(0)
result = shell.Run(cmd, 0, True)
Set output = fs.OpenTextFile(fs.BuildPath(fs.GetParentFolderName(WScript.ScriptFullName), "NVIDIA-Inspector-Startup.log"), 8, True)
output.WriteLine Now & " | exit code " & result
output.Close
WScript.Quit result
