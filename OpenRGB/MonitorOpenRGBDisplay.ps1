<#
.SYNOPSIS
Observe display state and update lighting.
.DESCRIPTION
Observe display state and update lighting. The expected result is lighting state and Controller.log.
.EXAMPLE
Get-Help .\MonitorOpenRGBDisplay.ps1 -Full
.NOTES
Name: MonitorOpenRGBDisplay.ps1
Component: OpenRGB
Maintainer: HomeLab
Execution: Scheduled
Trigger: \HomeLab\System\Hardware\StartOpenRGB
Parameters: ValidateOnly
Dependencies: OpenRGB
Permissions: Configured task principal
Inputs: OpenRGB and caller environment
Outputs: Lighting state and Controller.log
Logging: Task Scheduler history and worker output
ExitCodes: Check host status and worker diagnostics
SideEffects: Lighting state and Controller.log
Recovery: Inspect the last run and restore the previous script before retrying.
#>
param([switch]$ValidateOnly)
$script:ShahmMigrationOriginalDirectory = Join-Path $env:LOCALAPPDATA 'OpenRGB-Controller'
$ErrorActionPreference = 'Stop'
$exe = Join-Path $env:ProgramFiles 'OpenRGB\OpenRGB.exe'
$log = Join-Path $script:ShahmMigrationOriginalDirectory 'Controller.log'
if (-not $ValidateOnly -and (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne 'E26AE71162795A8ABCFB90C05C1572A00BA06CA63B886ACA57392A0138963B1E') {
    Add-Content -LiteralPath $log -Value ('{0:yyyy-MM-dd HH:mm:ss} | BLOCKED: OpenRGB executable changed; revalidate guarded controller' -f (Get-Date)) -Encoding utf8
    throw 'OpenRGB executable changed; revalidation required.'
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies @(
    'System.Windows.Forms', 'System.Drawing', 'System.Runtime', 'System.Net.Sockets', 'System.Net.Primitives',
    'System.Diagnostics.Process', 'System.ComponentModel.Primitives',
    'System.Windows.Forms.Primitives', 'System.Runtime.InteropServices', 'System.Threading.Tasks', 'System.IO'
) -TypeDefinition @"
using System;
using System.IO;
using System.Diagnostics;
using System.Net.Sockets;
using System.Text;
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
    int sessionState = -1;
    int desired = -1;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr OpenEvent(uint access, bool inherit, string name);
    [DllImport("kernel32.dll")]
    static extern uint WaitForSingleObject(IntPtr handle, uint timeout);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static bool PanelOff()
    {
        var handle = OpenEvent(0x00100000, false, @"Local\MonitorRemotePanelOff");
        if (handle == IntPtr.Zero) return false;
        try { return WaitForSingleObject(handle, 0) == 0; }
        finally { CloseHandle(handle); }
    }

    void UpdateDisplay()
    {
        int state = PanelOff() ? 0 : sessionState;
        if (state < 0 || desired == state) return;
        desired = state;
        lastApplied = -1;
        confirmAfterChange = state == 1;
        nextAttempt = DateTime.MinValue;
        WriteLog("Display queue " + (state == 0 ? "off" : "on"));
    }
    int serverPid = -1;
    long serverStart = 0;
    int starts = 0;
    DateTime nextStart = DateTime.MinValue;
    int lastApplied = -1;
    bool confirmAfterChange;
    DateTime nextAttempt = DateTime.MinValue;

    void WriteLog(string s)
    {
        try { File.AppendAllText(log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff") + " | " + s + Environment.NewLine); }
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
        WriteLog("GUARDED-V3 controller started; waiting for actual display notification");
        timer.Interval = 200;
        timer.Tick += (sender, args) => { UpdateDisplay(); ApplyPending(); };
        timer.Start();
    }

    protected override void SetVisibleCore(bool value) { base.SetVisibleCore(false); }

    // Use the already running SDK server. A new GUI client takes seconds to start.
    static void Send(BinaryWriter writer, int command, byte[] data)
    {
        writer.Write(0x4247524F); // ORGB, little endian
        writer.Write(0);
        writer.Write(command);
        writer.Write(data.Length);
        writer.Write(data);
        writer.Flush();
    }

    static byte[] Receive(BinaryReader reader, int command)
    {
        // Profile changes also generate unsolicited device update packets.
        for (int i = 0; i < 128; ++i)
        {
            if (reader.ReadInt32() != 0x4247524F) throw new InvalidDataException("Invalid SDK header");
            reader.ReadInt32();
            int type = reader.ReadInt32();
            int size = reader.ReadInt32();
            if (size < 0 || size > 8388608) throw new InvalidDataException("Invalid SDK packet length");
            byte[] data = reader.ReadBytes(size);
            if (data.Length != size) throw new EndOfStreamException();
            if (type == command) return data;
        }
        throw new InvalidDataException("No SDK acknowledgement");
    }

    static void ApplyProfile(string profile)
    {
        using var client = new TcpClient { NoDelay = true, SendTimeout = 1000, ReceiveTimeout = 1000 };
        if (!client.ConnectAsync("127.0.0.1", SdkPort).Wait(1000)) throw new TimeoutException("SDK connection timed out");
        using var stream = client.GetStream();
        using var writer = new BinaryWriter(stream);
        using var reader = new BinaryReader(stream);
        Send(writer, 40, BitConverter.GetBytes(6));
        if (BitConverter.ToInt32(Receive(reader, 40), 0) < 6) throw new InvalidDataException("SDK 6 required");
        Send(writer, 152, Encoding.UTF8.GetBytes(profile + "\0"));
        Send(writer, 156, Array.Empty<byte>());
        if (Encoding.UTF8.GetString(Receive(reader, 156)).TrimEnd('\0') != profile)
            throw new InvalidDataException("OpenRGB did not activate the requested profile");
    }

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
            var elapsed = Stopwatch.StartNew();
            ApplyProfile(profile);
            if (server.HasExited || !CheckListeners(server.Id, out ready) || !ready)
                throw new Exception("SDK owner changed during profile request");
            WriteLog("SDK active profile: " + profile + " in " + elapsed.ElapsedMilliseconds + " ms; serverPid=" + server.Id);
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
                sessionState = data.Value == 0 ? 0 : 1;
                UpdateDisplay();
                BeginInvoke(new Action(ApplyPending));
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
