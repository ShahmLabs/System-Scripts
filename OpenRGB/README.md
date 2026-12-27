# OpenRGB

The OpenRGB controller follows the Windows display state and adjusts lighting.

Review the controller directory and OpenRGB executable path in [MonitorOpenRGBDisplay.ps1](MonitorOpenRGBDisplay.ps1). The controller checks the installed executable against a pinned hash before starting.

From this folder, check compilation without starting the controller.

```powershell
pwsh -File .\MonitorOpenRGBDisplay.ps1 -ValidateOnly
```

The [scheduled task launcher](../TaskLaunchers/OpenRGBController.vbs) expects the script at `D:\Scripts\OpenRGB\MonitorOpenRGBDisplay.ps1`. Adjust the launcher paths for your installation.
