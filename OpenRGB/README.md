# OpenRGB display controller

[OpenRGB.Display.cs](OpenRGB.Display.cs) follows Windows display power and the Home Link panel-off event. It uses the existing OpenRGB SDK on 127.0.0.1 port 46742 and the on and off profiles. The controller checks the OpenRGB executable hash, session, process path and listener owner before dispatch. It shares the old controller's single-instance guard.

Build the x64 Windows application from this directory with the .NET Framework compiler. The check verifies the installed OpenRGB image without launching the controller or changing the lighting.

```powershell
New-Item -ItemType Directory -Force -Path bin
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /optimize+ /platform:x64 /r:System.Windows.Forms.dll /r:System.Drawing.dll /out:bin\OpenRGB.Display.exe OpenRGB.Display.cs
if ($LASTEXITCODE -ne 0) { throw 'Controller build failed' }
& .\bin\OpenRGB.Display.exe --check | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Revalidate the installed OpenRGB executable' }
```

Deploy the verified binary under Program Files\HomeLab\Maintenance. Update the existing StartOpenRGB task to launch it directly at sign-in. Keep the interactive user, run level, three one-minute retries and single-instance policy. Registration takes effect on the next start. Do not run the previous launcher alongside it.

The controller logs to %LOCALAPPDATA%\OpenRGB-Controller\Controller.log. Exit 1 indicates a startup or integrity failure. Exit 2 indicates invalid arguments. Exit 3 means another session controller owns the guard.

The prior [PowerShell controller](MonitorOpenRGBDisplay.ps1) and [VBScript launcher](../TaskLaunchers/OpenRGBController.vbs) remain for rollback of existing installations.
