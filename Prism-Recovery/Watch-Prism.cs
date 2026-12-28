using System;
using System.Diagnostics;
using System.IO;
using System.Threading;

internal static class WatchPrism
{
    private static int Main()
    {
        string exe = Path.Combine(Environment.GetFolderPath(
            Environment.SpecialFolder.LocalApplicationData), @"Prism\prism.exe");
        int sessionId = Process.GetCurrentProcess().SessionId;

        try
        {
            while (File.Exists(exe))
            {
                using (Process prism = FindPrism(exe, sessionId) ?? Process.Start(
                    new ProcessStartInfo(exe, "--background") {
                        UseShellExecute = false,
                        CreateNoWindow = true
                    }))
                {
                    GC.KeepAlive(prism.Handle);
                    prism.WaitForExit();
                    if (prism.ExitCode == 0)
                        return 0;
                }

                Thread.Sleep(TimeSpan.FromSeconds(10));
            }

            return 0;
        }
        catch
        {
            return 1;
        }
    }

    private static Process FindPrism(string exe, int sessionId)
    {
        Process match = null;
        foreach (Process candidate in Process.GetProcessesByName("prism"))
        {
            try
            {
                if (match == null && candidate.SessionId == sessionId &&
                    String.Equals(candidate.MainModule.FileName, exe, StringComparison.OrdinalIgnoreCase))
                {
                    match = candidate;
                    continue;
                }
            }
            catch (System.ComponentModel.Win32Exception) { }
            catch (InvalidOperationException) { }

            candidate.Dispose();
        }
        return match;
    }
}
