using System;
using System.Diagnostics;
using System.Security.Principal;
using System.Reflection;

[assembly: AssemblyTitle("HLV scheduled maintenance")]
[assembly: AssemblyProduct("HomeLab Visualiser")]

static class TaskHost
{
    static int Main(string[] args)
    {
        if (args.Length != 1) return 2;
        var user = new WindowsPrincipal(WindowsIdentity.GetCurrent());
        bool admin = user.IsInRole(WindowsBuiltInRole.Administrator);
        string command;
        switch (args[0])
        {
            case "tray":
            case "tray-check":
                if (admin) return 2;
                command = @"-File ""D:\Projects\Assistant\tray-startup.ps1""";
                if (args[0] == "tray-check") command += " -Check";
                break;
            case "health":
                if (admin) return 2;
                command = @"-File ""D:\Projects\Assistant\monitoring\health.ps1"" -Monitor";
                break;
            case "compact":
                if (!admin) return 2;
                command = @"-ExecutionPolicy Bypass -File ""D:\Docker\Maintenance\VHDX\Maintain-Docker.ps1""";
                break;
            default:
                return 2;
        }
        var start = new ProcessStartInfo(@"C:\Program Files\PowerShell\7\pwsh.exe") {
            UseShellExecute = false,
            CreateNoWindow = true,
            Arguments = "-NoLogo -NoProfile -NonInteractive " + command
        };
        try
        {
            using (var worker = Process.Start(start))
            {
                worker.WaitForExit();
                return worker.ExitCode;
            }
        }
        catch (System.ComponentModel.Win32Exception e) { return e.NativeErrorCode; }
    }
}
