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
        string executable = @"C:\Program Files\HomeLab\Workers\Assistant.TrayCheck.exe";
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
                executable = @"C:\Program Files\HomeLab\Workers\Assistant.Health.exe";
                if (admin) return 2;
                command = @"-File ""D:\Projects\Assistant\monitoring\health.ps1"" -Monitor";
                break;
            case "gaming":
                if (!admin) return 2;
                executable = @"C:\Program Files\HomeLab\Workers\AWAC.GpuPolicy.exe";
                command = @"-I -B -u ""C:\Program Files\HomeLab\Maintenance\Coordinator\GpuPolicy.py""";
                break;
            case "compact":
                executable = @"C:\Program Files\HomeLab\Workers\Docker.DiskMaintenance.exe";
                if (!admin) return 2;
                command = @"-ExecutionPolicy Bypass -File ""D:\Docker\Maintenance\VHDX\Maintain-Docker.ps1""";
                break;
            default:
                return 2;
        }
        var start = new ProcessStartInfo(executable) {
            UseShellExecute = false,
            CreateNoWindow = true,
            Arguments = args[0] == "gaming" ? command : "-NoLogo -NoProfile -NonInteractive " + command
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
