# System-Scripts

Windows utilities for PowerShell, scheduled tasks, Docker startup, OpenRGB lighting and uptime reminders.

Choose the folder for the task you need.

- [OpenRGB](OpenRGB) follows monitor power state and updates lighting.
- [PowerShellModules](PowerShellModules) contains shell and profile utilities.
- [TaskLaunchers](TaskLaunchers) contains launchers for scheduled Windows tasks.
- [Docker](Docker) handles startup and network checks.
- [Uptime](Uptime) contains reminder scripts.

Review the selected script’s paths, account and dependencies before scheduling it. The examples use host-specific paths and sample network addresses.

## Windows startup and maintenance

- [Docs MCP](TaskLaunchers/DocsMCP.c) serves OpenCode on loopback port 6280. Build with `./TaskLaunchers/Build-DocsMCP.ps1 -Destination ./build` using LLVM and the Windows SDK. Run `DocsMCP.Host.exe` as the signed-in user with standard privileges. It uses the installed Node.js and the global `@arabold/docs-mcp-server` package. Its one cache under `%LOCALAPPDATA%/DocsMcpServer/background` holds a byte-checked Node image named `DocsMCP.Server.exe`. The host falls back to installed Node when the named copy is unavailable. It appends to `service.log` and rotates at startup after 4 MiB. Keep the Python launcher for task rollback.

- [Maintenance](Maintenance) runs WinGet updates or GPG startup. Place the encrypted webhook and display name beside the worker as `Updates-webhook.dpapi` and `Updates-webhook-name.txt`, or use the GPG prefix. Keep these files private. The worker uses the current account's DPAPI protection. Review the GPG startup path before use.
- [Ollama autoload](Maintenance/OllamaAutoLoad) keeps a model resident. Leave it disabled while AWAC manages the same model.
- [GPU startup](GPU-Startup) takes a single quoted NVIDIA Inspector argument string. Supply settings for your own hardware.
- [Prism recovery](Prism-Recovery/Watch-Prism.cs) watches the current user's Prism instance. It retries after an abnormal exit and stops after a clean exit. The [release ZIP](https://github.com/ShahmLabs/System-Scripts/releases/latest) contains the Windows executable. Run it only if you want Prism to start in the background.

## Check the Prism build locally

From a Visual Studio Developer PowerShell with the .NET Framework compiler available, run the following command from the repository root.

~~~powershell
csc /nologo /optimize+ /target:winexe /out:"$env:TEMP\Watch-Prism.exe" .\Prism-Recovery\Watch-Prism.cs
~~~

Compiling does not register a startup task. For [maintenance](Maintenance), use the launcher beside its worker. For [OpenRGB](OpenRGB), build the display controller and update the existing sign-in task.

Set SSH_DRIVE_PEER to the SSH client address that uses mapped drives and SSH_MOBILE_PEER to the mobile client address. Other remote clients get plain paths. OpenRGB resolves its controller directory under LOCALAPPDATA and retains the executable integrity check.
