# FnLogger.ps1
# Logs what Windows receives from EVERY keyboard (Apple + laptop), so we can see
# which keys/Fn combos actually reach the OS. Read-only: it does not block, change
# or send any key. Nothing leaves your PC; output goes to fnlog.txt on your Desktop.
#
# Run it in Windows PowerShell (the blue powershell.exe, not pwsh):
#   powershell -ExecutionPolicy Bypass -File .\FnLogger.ps1
#
# Stop it by pressing Esc three times in a row (or it stops itself after -Seconds).
# NOTE: while it runs, everything you type is logged. Don't type passwords.

param([int]$Seconds = 240)

if ($PSVersionTable.PSEdition -eq 'Core') {
    Write-Host "Please run this in Windows PowerShell (powershell.exe), not pwsh."
    return
}

$src = @'
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

public class SinkForm : Form
{
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x00FF) { FnLogger.OnRawInput(m.LParam); }
        base.WndProc(ref m);
    }
    protected override void SetVisibleCore(bool value) { base.SetVisibleCore(false); }
}

public static class FnLogger
{
    const uint RIDI_DEVICENAME = 0x20000007;
    const uint RIDI_PREPARSEDDATA = 0x20000005;
    const uint RID_INPUT = 0x10000003;
    const uint RIDEV_PAGEONLY = 0x30;
    const uint RIDEV_INPUTSINK = 0x100;
    const int WH_KEYBOARD_LL = 13;

    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTDEVICE { public ushort UsagePage; public ushort Usage; public uint Flags; public IntPtr Target; }
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTDEVICELIST { public IntPtr Device; public uint Type; }
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTHEADER { public uint Type; public uint Size; public IntPtr Device; public IntPtr WParam; }

    delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")] static extern uint GetRawInputDeviceList(IntPtr list, ref uint num, uint size);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint GetRawInputDeviceInfo(IntPtr dev, uint cmd, IntPtr data, ref uint size);
    [DllImport("user32.dll")] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] devs, uint num, uint size);
    [DllImport("user32.dll")] static extern uint GetRawInputData(IntPtr hRaw, uint cmd, IntPtr data, ref uint size, uint headerSize);
    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, LowLevelKeyboardProc proc, IntPtr mod, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr ppd, IntPtr caps);
    [DllImport("hid.dll")] static extern int HidP_GetButtonCaps(int type, IntPtr caps, ref ushort len, IntPtr ppd);
    [DllImport("hid.dll")] static extern int HidP_GetValueCaps(int type, IntPtr caps, ref ushort len, IntPtr ppd);

    static StreamWriter log;
    static Stopwatch clock;
    static long lastEvent = -100000;
    static IntPtr hook = IntPtr.Zero;
    static LowLevelKeyboardProc hookProc = HookCb;
    static int escCount = 0;
    static System.Collections.Generic.Dictionary<long, int> ids = new System.Collections.Generic.Dictionary<long, int>();

    static void Write(string s)
    {
        Console.WriteLine(s);
        if (log != null) { log.WriteLine(s); }
    }

    static void Event(string s)
    {
        long t = clock.ElapsedMilliseconds;
        if (t - lastEvent > 1500) { Write(""); Write("------------------------------"); }
        lastEvent = t;
        Write(string.Format("[{0,7} ms] {1}", t, s));
    }

    static string DevName(IntPtr dev)
    {
        uint n = 0;
        GetRawInputDeviceInfo(dev, RIDI_DEVICENAME, IntPtr.Zero, ref n);
        if (n == 0) { return "?"; }
        IntPtr b = Marshal.AllocHGlobal((int)n * 2 + 2);
        try
        {
            GetRawInputDeviceInfo(dev, RIDI_DEVICENAME, b, ref n);
            return Marshal.PtrToStringUni(b);
        }
        finally { Marshal.FreeHGlobal(b); }
    }

    static string Tag(IntPtr dev)
    {
        int id;
        if (!ids.TryGetValue(dev.ToInt64(), out id))
        {
            id = ids.Count + 1;
            ids[dev.ToInt64()] = id;
            Write("  (new device seen) #" + id + "  " + DevName(dev));
        }
        return "#" + id;
    }

    static bool IsVendor(int page) { return page >= 0xFF00 || page == 0xFF; }

    static void DumpCaps(IntPtr dev)
    {
        uint n = 0;
        GetRawInputDeviceInfo(dev, RIDI_PREPARSEDDATA, IntPtr.Zero, ref n);
        if (n == 0) { Write("      (no parsed HID descriptor available)"); return; }
        IntPtr ppd = Marshal.AllocHGlobal((int)n);
        IntPtr caps = Marshal.AllocHGlobal(256);
        try
        {
            if (GetRawInputDeviceInfo(dev, RIDI_PREPARSEDDATA, ppd, ref n) == uint.MaxValue) { Write("      (could not read descriptor)"); return; }
            if (HidP_GetCaps(ppd, caps) != 0x00110000) { Write("      (HidP_GetCaps failed)"); return; }
            int usage = Marshal.ReadInt16(caps, 0) & 0xFFFF;
            int page = Marshal.ReadInt16(caps, 2) & 0xFFFF;
            int nBtn = Marshal.ReadInt16(caps, 46) & 0xFFFF;
            int nVal = Marshal.ReadInt16(caps, 48) & 0xFFFF;
            Write(string.Format("      top-level collection: page 0x{0:X2} usage 0x{1:X2}", page, usage));
            DumpList(ppd, nBtn, true);
            DumpList(ppd, nVal, false);
        }
        finally { Marshal.FreeHGlobal(ppd); Marshal.FreeHGlobal(caps); }
    }

    static void DumpList(IntPtr ppd, int count, bool buttons)
    {
        if (count == 0) { return; }
        IntPtr buf = Marshal.AllocHGlobal(count * 72 + 16);
        try
        {
            ushort len = (ushort)count;
            int st = buttons ? HidP_GetButtonCaps(0, buf, ref len, ppd) : HidP_GetValueCaps(0, buf, ref len, ppd);
            if (st != 0x00110000) { Write("      (caps query failed)"); return; }
            for (int i = 0; i < len; i++)
            {
                int b = i * 72;
                int page = Marshal.ReadInt16(buf, b) & 0xFFFF;
                int rid = Marshal.ReadByte(buf, b + 2);
                int isRange = Marshal.ReadByte(buf, b + 12);
                int umin = Marshal.ReadInt16(buf, b + 56) & 0xFFFF;
                int umax = Marshal.ReadInt16(buf, b + 58) & 0xFFFF;
                string u = (isRange != 0) ? string.Format("0x{0:X2}-0x{1:X2}", umin, umax) : string.Format("0x{0:X2}", umin);
                Write(string.Format("      {0,-7} reportID={1} page=0x{2:X2} usage={3}{4}",
                    buttons ? "buttons" : "values", rid, page, u, IsVendor(page) ? "   <-- VENDOR-DEFINED" : ""));
            }
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static void Enumerate()
    {
        uint n = 0;
        uint sz = (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICELIST));
        GetRawInputDeviceList(IntPtr.Zero, ref n, sz);
        IntPtr buf = Marshal.AllocHGlobal((int)(n * sz) + 16);
        try
        {
            GetRawInputDeviceList(buf, ref n, sz);
            Write("== Devices Windows knows about (keyboards and HID) ==");
            for (int i = 0; i < n; i++)
            {
                int off = (int)(i * sz);
                IntPtr dev = Marshal.ReadIntPtr(buf, off);
                int type = Marshal.ReadInt32(buf, off + IntPtr.Size);
                if (type == 0) { continue; }
                string tag = Tag(dev);
                Write(string.Format("  {0}  type={1}  {2}", tag, type == 1 ? "KEYBOARD" : "HID", DevName(dev)));
                DumpCaps(dev);
            }
            Write("");
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static void Reg(ushort page, ushort usage, uint flags, IntPtr h)
    {
        RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
        d[0].UsagePage = page; d[0].Usage = usage; d[0].Flags = flags; d[0].Target = h;
        bool ok = RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)));
        Write(string.Format("  listen page 0x{0:X2} usage 0x{1:X2}: {2}", page, usage, ok ? "ok" : "FAILED"));
    }

    public static void OnRawInput(IntPtr hRaw)
    {
        uint size = 0;
        uint hs = (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER));
        GetRawInputData(hRaw, RID_INPUT, IntPtr.Zero, ref size, hs);
        if (size == 0) { return; }
        IntPtr buf = Marshal.AllocHGlobal((int)size);
        try
        {
            if (GetRawInputData(hRaw, RID_INPUT, buf, ref size, hs) != size) { return; }
            uint type = (uint)Marshal.ReadInt32(buf, 0);
            IntPtr dev = Marshal.ReadIntPtr(buf, 8);
            int off = (int)hs;
            string tag = Tag(dev);
            if (type == 1)
            {
                int make = Marshal.ReadInt16(buf, off) & 0xFFFF;
                int flags = Marshal.ReadInt16(buf, off + 2) & 0xFFFF;
                int vkey = Marshal.ReadInt16(buf, off + 6) & 0xFFFF;
                int msg = Marshal.ReadInt32(buf, off + 8);
                bool up = (flags & 1) != 0;
                Event(string.Format("RAW-KEYBOARD {0}  vk=0x{1:X2} ({2})  scan=0x{3:X2}  flags=0x{4:X}  {5}",
                    tag, vkey, ((Keys)vkey).ToString(), make, flags, up ? "UP" : "DOWN"));
            }
            else if (type == 2)
            {
                int sizeHid = Marshal.ReadInt32(buf, off);
                int count = Marshal.ReadInt32(buf, off + 4);
                for (int c = 0; c < count; c++)
                {
                    StringBuilder sb = new StringBuilder();
                    for (int i = 0; i < sizeHid; i++)
                    {
                        sb.Append(Marshal.ReadByte(buf, off + 8 + c * sizeHid + i).ToString("X2")).Append(' ');
                    }
                    Event(string.Format("RAW-HID      {0}  report: {1}", tag, sb.ToString().Trim()));
                }
            }
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static IntPtr HookCb(int nCode, IntPtr wParam, IntPtr lParam)
    {
        if (nCode >= 0)
        {
            int vk = Marshal.ReadInt32(lParam, 0);
            int sc = Marshal.ReadInt32(lParam, 4);
            int fl = Marshal.ReadInt32(lParam, 8);
            int msg = wParam.ToInt32();
            bool up = (msg == 0x101 || msg == 0x105);
            Event(string.Format("  APP-SEES   vk=0x{0:X2} ({1})  scan=0x{2:X2}  flags=0x{3:X2}  {4}{5}",
                vk, ((Keys)vk).ToString(), sc, fl, up ? "UP" : "DOWN", (fl & 0x10) != 0 ? "  (injected)" : ""));
            if (!up)
            {
                if (vk == 0x1B) { escCount++; } else { escCount = 0; }
                if (escCount >= 3) { Application.ExitThread(); }
            }
        }
        return CallNextHookEx(hook, nCode, wParam, lParam);
    }

    public static void Run(int seconds, string path)
    {
        log = new StreamWriter(path, false, new UTF8Encoding(false));
        log.AutoFlush = true;
        clock = Stopwatch.StartNew();
        SinkForm form = new SinkForm();
        IntPtr h = form.Handle;

        Write("FnLogger started " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "   Windows " + Environment.OSVersion.Version);
        Write("");
        Enumerate();

        Write("== Registering listeners ==");
        Reg(0x01, 0x06, RIDEV_INPUTSINK, h);               // keyboards
        Reg(0x0C, 0x01, RIDEV_INPUTSINK, h);               // consumer / media keys
        Reg(0x01, 0x80, RIDEV_INPUTSINK, h);               // system control
        Reg(0xFF, 0x00, RIDEV_PAGEONLY | RIDEV_INPUTSINK, h);   // vendor page 0xFF (Apple Fn lives here)
        Reg(0xFF01, 0x00, RIDEV_PAGEONLY | RIDEV_INPUTSINK, h); // Apple vendor keyboard page
        Write("");

        hook = SetWindowsHookEx(WH_KEYBOARD_LL, hookProc, GetModuleHandle(Process.GetCurrentProcess().MainModule.ModuleName), 0);
        Write("  keyboard hook (what apps would see): " + (hook != IntPtr.Zero ? "ok" : "FAILED"));
        Write("");
        Write("Listening. Press keys now, pausing ~2 seconds between each test.");
        Write("Press Esc three times in a row to stop (auto-stops after " + seconds + " s).");

        Timer t = new Timer();
        t.Interval = seconds * 1000;
        t.Tick += delegate { Application.ExitThread(); };
        t.Start();
        Application.Run();

        t.Stop();
        if (hook != IntPtr.Zero) { UnhookWindowsHookEx(hook); }
        Write("");
        Write("Stopped.");
        log.Close();
    }
}
'@

Add-Type -TypeDefinition $src -ReferencedAssemblies System.Windows.Forms, System.Drawing

$logPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'fnlog.txt'
[FnLogger]::Run($Seconds, $logPath)
Write-Host ""
Write-Host "Done. Log saved to: $logPath"
