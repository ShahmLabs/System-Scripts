param([switch]$ValidateOnly)
$script:ShahmMigrationOriginalDirectory = 'C:\Users\LabUser\AppData\Local\OpenRGB-Controller'
$ErrorActionPreference = 'Stop'
$exe = 'C:\Program Files\OpenRGB\OpenRGB.exe'
$log = Join-Path $script:ShahmMigrationOriginalDirectory 'Controller.log'
if (-not $ValidateOnly -and (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne 'E26AE71162795A8ABCFB90C05C1572A00BA06CA63B886ACA57392A0138963B1E') {
    Add-Content -LiteralPath $log -Value ('{0:yyyy-MM-dd HH:mm:ss} | BLOCKED: OpenRGB executable changed; revalidate guarded controller' -f (Get-Date)) -Encoding utf8
    throw 'OpenRGB executable changed; revalidation required.'
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies @(
    'System.Windows.Forms', 'System.Drawing', 'System.Runtime',
    'System.Diagnostics.Process', 'System.ComponentModel.Primitives',
    'System.Windows.Forms.Primitives', 'System.Runtime.InteropServices', 'System.Threading.Tasks', 'System.IO'
) -TypeDefinition @"
using System;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public sealed class OpenRGBPowerWindow : Form
{
    const int WM_POWERBROADCAST = 0x0218;
    const int PBT_POWERSETTINGCHANGE = 0x8013;
    const int DEVICE_NOTIFY_WINDOW_HANDLE = 0;
    const int SdkPort = 46742;
    [DllImport("iphlpapi.dll", SetLastError = true)]
    static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int tableClass, uint reserved);
    // MIB_TCPROW_OWNER_PID and MIB_TCP6ROW_OWNER_PID listener tables.
    // Refuse unknown, shared, wildcard, or non-loopback listeners.
    static bool CheckListeners(int expectedPid, out bool hasIpv4)
    {
        hasIpv4 = false;
        foreach (int family in new int[] { 2, 23 })
        {
            int size = 0;
            uint rc = GetExtendedTcpTable(IntPtr.Zero, ref size, false, family, 3, 0);
            if (rc != 122 || size < 4 || size > 16777216) throw new Exception("TCP listener inventory unavailable: " + rc);
            IntPtr buf = Marshal.AllocHGlobal(size);
            try
            {
                int allocated = size;
                rc = GetExtendedTcpTable(buf, ref size, false, family, 3, 0);
                if (rc != 0) throw new Exception("TCP listener inventory changed: " + rc);
                int count = Marshal.ReadInt32(buf);
                int rowSize = family == 2 ? 24 : 56;
                if (count < 0 || count > (allocated - 4) / rowSize) throw new Exception("Invalid TCP listener inventory");
                for (int i=0;i<count;i++)
                {
                    IntPtr r = IntPtr.Add(buf, 4 + i*rowSize);
                    int portOffset = family == 2 ? 8 : 20;
                    int port = (Marshal.ReadByte(r,portOffset) << 8) | Marshal.ReadByte(r,portOffset+1);
                    if (port != SdkPort) continue;
                    int pid = Marshal.ReadInt32(r, family == 2 ? 20 : 52);
                    if (expectedPid <= 0 || pid != expectedPid) return false;
                    if (family == 2)
                    {
                        if (Marshal.ReadInt32(r,4) != 0x0100007F) return false;
                        hasIpv4 = true;
                    }
                    else
                    {
                        for (int j=0;j<15;j++) if (Marshal.ReadByte(r,j) != 0) return false;
                        if (Marshal.ReadByte(r,15) != 1) return false;
                    }
                }
            }
            finally { Marshal.FreeHGlobal(buf); }
        }
        return true;
    }
    static readonly Guid DisplayGuid = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
    [StructLayout(LayoutKind.Sequential)]
    struct PowerSetting { public Guid Guid; public uint Length; public uint Value; }
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr RegisterPowerSettingNotification(IntPtr hwnd, ref Guid guid, int flags);
    [DllImport("user32.dll")]
    static extern bool UnregisterPowerSettingNotification(IntPtr handle);

    readonly string exe, log;
    readonly long exeLength;
    readonly DateTime exeWriteUtc;
    readonly Timer timer = new Timer();
    IntPtr registration;
    int desired = -1;
    int serverPid = -1;
    long serverStart = 0;
    int starts = 0;
    DateTime nextStart = DateTime.MinValue;
    int lastApplied = -1;
    bool confirmAfterChange;
    DateTime nextAttempt = DateTime.MinValue;

    void WriteLog(string s)
    {
        try { File.AppendAllText(log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " | " + s + Environment.NewLine); }
        catch { }
    }

    public OpenRGBPowerWindow(string executable, string logfile)
    {
        exe = executable;
        log = logfile;
        exeLength = new FileInfo(exe).Length;
        exeWriteUtc = File.GetLastWriteTimeUtc(exe);
        ShowInTaskbar = false;
        FormBorderStyle = FormBorderStyle.None;
        Opacity = 0;
        Width = 1;
        Height = 1;
        var guid = DisplayGuid;
        registration = RegisterPowerSettingNotification(Handle, ref guid, DEVICE_NOTIFY_WINDOW_HANDLE);
        if (registration == IntPtr.Zero) throw new Exception("Display notification registration failed: " + Marshal.GetLastWin32Error());
        WriteLog("GUARDED-V2 controller started; waiting for actual display notification");
        timer.Interval = 1500;
        timer.Tick += (sender, args) => ApplyPending();
        timer.Start();
    }

    protected override void SetVisibleCore(bool value) { base.SetVisibleCore(false); }

    void ApplyPending()
    {
        if (DateTime.Now < nextAttempt) return;
        timer.Stop();
        Process[] peers = null;
        try
        {
            if (new FileInfo(exe).Length != exeLength || File.GetLastWriteTimeUtc(exe) != exeWriteUtc)
                throw new Exception("OpenRGB executable changed; restart and revalidate before dispatch");
            peers = Process.GetProcessesByName("OpenRGB");
            if (peers.Length > 1) throw new Exception("Multiple OpenRGB processes; no launch or profile command allowed");
            if (peers.Length == 0)
            {
                serverPid = -1; serverStart = 0; lastApplied = -1;
                bool unused;
                if (!CheckListeners(-1, out unused)) throw new Exception("SDK port already owned; no GUI launch");
                if (starts >= 3) throw new Exception("GUI restart limit reached; manual intervention required");
                if (DateTime.Now < nextStart) return;
                nextStart = DateTime.Now.AddSeconds(90);
                starts++;
                var gui = new ProcessStartInfo(exe);
                gui.WorkingDirectory = Path.GetDirectoryName(exe);
                gui.Arguments = "--gui --startminimized --noautoconnect --server --server-host 127.0.0.1 --server-port " + SdkPort;
                gui.UseShellExecute = false;
                gui.CreateNoWindow = true;
                using (var p = Process.Start(gui))
                {
                    if (p == null) throw new Exception("GUI launch failed");
                    WriteLog("Single GUI started pid=" + p.Id + "; SDK readiness pending");
                }
                nextAttempt = DateTime.Now.AddSeconds(10);
                return;
            }
            var server = peers[0];
            if (server.SessionId != Process.GetCurrentProcess().SessionId ||
                !String.Equals(server.MainModule.FileName, exe, StringComparison.OrdinalIgnoreCase))
                throw new Exception("OpenRGB owner/path/session mismatch");
            long started = server.StartTime.ToUniversalTime().Ticks;
            if (serverPid != server.Id || serverStart != started)
            {
                serverPid = server.Id; serverStart = started; lastApplied = -1;
            }
            bool ready;
            if (!CheckListeners(server.Id, out ready)) throw new Exception("SDK port has an unexpected owner or non-loopback bind");
            if (!ready) throw new Exception("Existing GUI has no verified IPv4 loopback SDK listener; no client launched");
            if (desired < 0 || desired == lastApplied) { nextAttempt = DateTime.Now.AddSeconds(5); return; }
            if (server.HasExited) throw new Exception("SDK owner exited before dispatch");
            int state = desired;
            string profile = state == 0 ? "off" : "on";
            // These two profiles contain only a base color. Send it to every SDK device.
            string color = state == 0 ? "000000" : "FFFFFF";
            var info = new ProcessStartInfo(exe);
            info.WorkingDirectory = Path.GetDirectoryName(exe);
            // Explicit client plus no local hardware discovery, including on connection failure.
            info.Arguments = "--client 127.0.0.1:" + SdkPort + " --nodetect --verbose --color " + color;
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.WindowStyle = ProcessWindowStyle.Hidden;
            info.RedirectStandardOutput = true;
            info.RedirectStandardError = true;
            using (var proc = Process.Start(info))
            {
                if (proc == null) throw new Exception("SDK client launch failed");
                var stdout = proc.StandardOutput.ReadToEndAsync();
                var stderr = proc.StandardError.ReadToEndAsync();
                if (!proc.WaitForExit(15000))
                {
                    // Only terminate the exact client created by this controller, never the GUI.
                    try { proc.Kill(true); proc.WaitForExit(3000); } catch { }
                    throw new Exception("SDK profile client timed out; owned client termination attempted");
                }
                if (!stdout.Wait(2000) || !stderr.Wait(2000)) throw new Exception("SDK client output incomplete");
                string output = stdout.Result + "\n" + stderr.Result;
                if (proc.ExitCode != 0 || output.IndexOf("Connection attempt failed", StringComparison.OrdinalIgnoreCase)>=0 ||
                    output.IndexOf("Start device detection", StringComparison.OrdinalIgnoreCase)>=0 ||
                    output.IndexOf("Error:", StringComparison.OrdinalIgnoreCase)>=0 ||
                    output.IndexOf("[Error", StringComparison.OrdinalIgnoreCase)>=0)
                    throw new Exception("SDK client returned failure or hardware-detection marker; exit=" + proc.ExitCode);
                if (server.HasExited || !CheckListeners(server.Id, out ready) || !ready)
                    throw new Exception("SDK owner changed during profile request");
                WriteLog("SDK profile request completed: " + profile + " serverPid=" + server.Id + " clientPid=" + proc.Id + "; physical RGB state not verified");
            }
            // Reapply once after wake, when USB and SMBus devices have settled.
            if (confirmAfterChange)
            {
                confirmAfterChange = false;
                nextAttempt = DateTime.Now.AddSeconds(6);
            }
            else lastApplied = state;
        }
        catch (Exception ex)
        {
            WriteLog("BLOCKED: " + ex.Message);
            nextAttempt = DateTime.Now.AddSeconds(30);
        }
        finally
        {
            if (peers != null) foreach (var p in peers) p.Dispose();
            timer.Start();
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WM_POWERBROADCAST && m.WParam.ToInt64() == PBT_POWERSETTINGCHANGE && m.LParam != IntPtr.Zero)
        {
            var data = (PowerSetting)Marshal.PtrToStructure(m.LParam, typeof(PowerSetting));
            if (data.Guid == DisplayGuid && data.Length >= 4 && data.Value <= 2)
            {
                int state = data.Value == 0 ? 0 : 1;
                if (desired != state)
                {
                    desired = state;
                    lastApplied = -1;
                    confirmAfterChange = true;
                    nextAttempt = DateTime.MinValue;
                    WriteLog("Display state " + data.Value + ", queue " + (state == 0 ? "off" : "on"));
                }
            }
        }
        base.WndProc(ref m);
    }

    protected override void Dispose(bool disposing)
    {
        if (registration != IntPtr.Zero) { UnregisterPowerSettingNotification(registration); registration = IntPtr.Zero; }
        if (disposing) timer.Dispose();
        base.Dispose(disposing);
    }
    public static void Run(string exe, string log) { Application.Run(new OpenRGBPowerWindow(exe, log)); }
}
"@
if ($ValidateOnly) { Write-Output 'C# compilation passed; no controller started'; return }
$mutex = [Threading.Mutex]::new($false,'Local\OpenRGBDisplayControllerGuardedV1')
$held = $false
try {
    try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (-not $held) { throw 'Another guarded OpenRGB controller is active in this session.' }
    [OpenRGBPowerWindow]::Run($exe, $log)
} finally {
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
