// FnLayer.cs
// A tiny user-mode "Fn layer" for an Apple keyboard on Windows.
//
//   Hold F19 (your stand-in Fn key) and press:
//     F1 / F2   brightness down / up   (external monitor via DDC/CI; hold Shift for the laptop panel)
//     F7 F8 F9  previous / play-pause / next
//     F10       mute
//     F11 / F12 volume down / up
//   Tap F19 on its own (under 400 ms) and it sends the Context Menu key, as before.
//
// No driver, no admin rights. It only uses documented Windows APIs:
//   keyboard hook + SendInput (keys), WMI (laptop panel), Monitor Configuration API (external monitor).
// Close it from the tray icon (or end FnLayer.exe in Task Manager) and everything reverts.
//
// Build with Build-FnLayer.ps1 (uses the C# compiler that ships with Windows).
// Run with "--log" to write a debug log to %TEMP%\FnLayer.log.
// Run with "--bench" to time the keyboard hook; a summary is written to %TEMP%\FnLayer-bench.txt on exit.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        bool created;
        using (Mutex mutex = new Mutex(true, "FnLayer-single-instance-F19", out created))
        {
            if (!created) { return; }
            Application.EnableVisualStyles();
            Application.Run(new FnLayerContext(Array.IndexOf(args, "--log") >= 0, Array.IndexOf(args, "--bench") >= 0));
            GC.KeepAlive(mutex);
        }
    }
}

class FnLayerContext : ApplicationContext
{
    // ---------------- settings ----------------
    const int FnVk = 0x82;          // F19 acts as Fn
    const int TapMs = 400;          // a press shorter than this, with nothing else pressed, counts as a tap
    const int Step = 5;             // brightness change per key press (0-100 scale)
    const int MinStepGapMs = 90;    // limits how fast held keys change brightness
    const int VkApps = 0x5D;        // Context Menu key (sent on a tap of Fn)
    const int VkShift = 0x10;

    // ---------------- native ----------------
    delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);
    delegate bool MonitorEnumProc(IntPtr hMon, IntPtr hdc, IntPtr rect, IntPtr data);
    delegate void ActionFn(bool autoRepeat);

    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)]
    struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public INPUTUNION u; }

    [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, LowLevelKeyboardProc proc, IntPtr mod, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc proc, IntPtr data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfoW(IntPtr hMon, IntPtr info);
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMon, out uint count);
    [DllImport("dxva2.dll")] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMon, uint count, IntPtr array);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitors(uint count, IntPtr array);
    [DllImport("dxva2.dll")] static extern bool GetMonitorCapabilities(IntPtr h, out uint caps, out uint temps);
    [DllImport("dxva2.dll")] static extern bool GetMonitorBrightness(IntPtr h, out uint min, out uint cur, out uint max);
    [DllImport("dxva2.dll")] static extern bool SetMonitorBrightness(IntPtr h, uint level);

    // ---------------- state ----------------
    static readonly Stopwatch clock = Stopwatch.StartNew();
    readonly bool logging;
    readonly string logPath = Path.Combine(Path.GetTempPath(), "FnLayer.log");

    NotifyIcon tray;
    IntPtr hook = IntPtr.Zero;
    LowLevelKeyboardProc hookProc;
    volatile bool enabled = true;

    bool fnDown;
    bool fnUsed;
    long fnDownAt;
    readonly HashSet<int> swallowUp = new HashSet<int>();
    readonly Dictionary<int, ActionFn> map = new Dictionary<int, ActionFn>();
    long lastBright = -100000;

    // brightness worker (keeps slow monitor/WMI calls off the keyboard hook)
    readonly object qLock = new object();
    readonly AutoResetEvent wake = new AutoResetEvent(false);
    int pendingExternal;
    int pendingLaptop;
    volatile bool quit;
    volatile HashSet<string> ddcNames;   // display names that answered DDC/CI brightness; null = rescan

    // hook timing (only used with --bench; the hook runs on one thread, so no lock is needed)
    const int BenchMax = 200000;
    const int KindTyping = 0, KindInjected = 1, KindFnKey = 2, KindFnUnmapped = 3, KindRelease = 4,
              KindVolume = 5, KindVolumeRepeat = 6, KindMedia = 7, KindBrightness = 8, BenchKinds = 9;
    static readonly string[] KindNames = new string[] {
        "Typing (passed through)", "Our own injected keys", "Fn key itself (F19)", "Fn held, unmapped key",
        "Release of a handled key", "Volume (first press)", "Volume (auto-repeat)", "Media and mute", "Brightness" };
    readonly bool benchOn;
    readonly long[] benchTicks;
    readonly byte[] benchKinds;
    readonly long[] benchFirst = new long[BenchKinds];      // the very first event of each kind (includes one-time start-up cost)
    readonly bool[] benchHaveFirst = new bool[BenchKinds];
    int benchKind;                                          // what the event being handled turned out to be
    int benchCount;
    int benchDropped;
    readonly string benchPath = Path.Combine(Path.GetTempPath(), "FnLayer-bench.txt");

    public FnLayerContext(bool log, bool bench)
    {
        logging = log;
        benchOn = bench;
        if (bench) { benchTicks = new long[BenchMax]; benchKinds = new byte[BenchMax]; }
        BuildMap();

        hookProc = HookCb;
        hook = SetWindowsHookEx(13, hookProc, GetModuleHandle(Process.GetCurrentProcess().MainModule.ModuleName), 0);
        if (hook == IntPtr.Zero)
        {
            MessageBox.Show("Could not install the keyboard hook.", "Fn layer");
            ExitThread();
            return;
        }

        Microsoft.Win32.SystemEvents.DisplaySettingsChanged += delegate { ddcNames = null; };

        Thread worker = new Thread(WorkerLoop);
        worker.IsBackground = true;
        worker.Start();

        ContextMenuStrip menu = new ContextMenuStrip();
        ToolStripMenuItem toggle = new ToolStripMenuItem("Enabled");
        toggle.Checked = true;
        toggle.CheckOnClick = true;
        toggle.CheckedChanged += delegate { enabled = toggle.Checked; fnDown = false; swallowUp.Clear(); };
        menu.Items.Add(toggle);
        menu.Items.Add("Exit", null, delegate { ExitThread(); });

        tray = new NotifyIcon();
        tray.Icon = SystemIcons.Application;
        tray.Text = "Fn layer (hold F19)";
        tray.ContextMenuStrip = menu;
        tray.Visible = true;

        Log("started");
    }

    protected override void ExitThreadCore()
    {
        quit = true;
        wake.Set();
        if (hook != IntPtr.Zero) { UnhookWindowsHookEx(hook); hook = IntPtr.Zero; }
        if (benchOn) { WriteBench(); }
        if (tray != null) { tray.Visible = false; tray.Dispose(); tray = null; }
        base.ExitThreadCore();
    }

    void Log(string s)
    {
        if (!logging) { return; }
        try { File.AppendAllText(logPath, DateTime.Now.ToString("HH:mm:ss.fff") + "  " + s + Environment.NewLine); }
        catch { }
    }

    // ---------------- key mapping (Mac-style F row) ----------------
    void BuildMap()
    {
        map[0x70] = delegate(bool r) { Brightness(-Step); };        // F1  brightness down
        map[0x71] = delegate(bool r) { Brightness(Step); };         // F2  brightness up
        map[0x76] = delegate(bool r) { Press(0xB1, r, false); };    // F7  previous track
        map[0x77] = delegate(bool r) { Press(0xB3, r, false); };    // F8  play / pause
        map[0x78] = delegate(bool r) { Press(0xB0, r, false); };    // F9  next track
        map[0x79] = delegate(bool r) { Press(0xAD, r, false); };    // F10 mute
        map[0x7A] = delegate(bool r) { Press(0xAE, r, true); };     // F11 volume down (repeats while held)
        map[0x7B] = delegate(bool r) { Press(0xAF, r, true); };     // F12 volume up   (repeats while held)
    }

    // ---------------- keyboard hook ----------------
    IntPtr HookCb(int nCode, IntPtr wParam, IntPtr lParam)
    {
        long t0 = benchOn ? Stopwatch.GetTimestamp() : 0;
        benchKind = KindTyping;
        bool swallow = false;
        try
        {
            if (nCode >= 0 && enabled)
            {
                int vk = Marshal.ReadInt32(lParam, 0);
                int flags = Marshal.ReadInt32(lParam, 8);
                int msg = wParam.ToInt32();
                bool injected = (flags & 0x10) != 0;
                bool up = (msg == 0x101 || msg == 0x105);
                if (injected) { benchKind = KindInjected; }
                swallow = !injected && Handle(vk, up);
            }
        }
        catch (Exception ex) { Log("hook error: " + ex.Message); }
        // time only our own work: stop the clock before handing over to the next hook in the chain
        if (benchOn) { RecordBench(Stopwatch.GetTimestamp() - t0, benchKind); }
        if (swallow) { return new IntPtr(1); }
        return CallNextHookEx(IntPtr.Zero, nCode, wParam, lParam);
    }

    // ---------------- hook timing (--bench) ----------------
    void RecordBench(long ticks, int kind)
    {
        if (!benchHaveFirst[kind]) { benchHaveFirst[kind] = true; benchFirst[kind] = ticks; }
        if (benchCount < BenchMax) { benchKinds[benchCount] = (byte)kind; benchTicks[benchCount++] = ticks; }
        else { benchDropped++; }
    }

    // Summary line for one set of samples (already sorted).
    static string Summarise(string name, long[] sorted, int n, bool haveFirst, long first, double usPerTick)
    {
        string line = name + ": " + (n + (haveFirst ? 1 : 0)) + " events";
        if (haveFirst) { line += ", first " + (first * usPerTick).ToString("F1") + " us"; }
        if (n > 0)
        {
            line += ", then median " + (Pct(sorted, 0.50) * usPerTick).ToString("F1")
                  + " / 95th " + (Pct(sorted, 0.95) * usPerTick).ToString("F1")
                  + " / 99th " + (Pct(sorted, 0.99) * usPerTick).ToString("F1")
                  + " / slowest " + (sorted[n - 1] * usPerTick).ToString("F1") + " us";
        }
        return line;
    }

    void WriteBench()
    {
        try
        {
            int total = benchCount;
            double usPerTick = 1000000.0 / Stopwatch.Frequency;
            Process me = Process.GetCurrentProcess();
            System.Text.StringBuilder sb = new System.Text.StringBuilder();
            sb.AppendLine("Fn Layer hook timing (time spent in our own hook code per key event)");
            sb.AppendLine("Events: " + total + (benchDropped > 0 ? "  (+" + benchDropped + " not recorded)" : ""));

            long[] all = new long[total];
            Array.Copy(benchTicks, all, total);
            Array.Sort(all);
            sb.AppendLine(Summarise("All events", all, total, false, 0, usPerTick));
            sb.AppendLine("");
            sb.AppendLine("By kind (the first event of each kind is listed separately because it includes one-time start-up cost):");

            for (int k = 0; k < BenchKinds; k++)
            {
                // the first event of a kind is stored in benchFirst, so skip its copy in the main list
                long[] mine = new long[total];
                int n = 0;
                bool skippedFirst = false;
                for (int i = 0; i < total; i++)
                {
                    if (benchKinds[i] != k) { continue; }
                    if (!skippedFirst) { skippedFirst = true; continue; }
                    mine[n++] = benchTicks[i];
                }
                Array.Sort(mine, 0, n);
                long[] trimmed = new long[n];
                Array.Copy(mine, trimmed, n);
                if (!benchHaveFirst[k]) { sb.AppendLine(KindNames[k] + ": none"); continue; }
                sb.AppendLine(Summarise(KindNames[k], trimmed, n, true, benchFirst[k], usPerTick));
            }

            sb.AppendLine("");
            sb.AppendLine("Peak working set (MB): " + (me.PeakWorkingSet64 / 1048576.0).ToString("F1"));
            sb.AppendLine("Private memory (MB, committed): " + (me.PrivateMemorySize64 / 1048576.0).ToString("F1"));
            File.WriteAllText(benchPath, sb.ToString());
        }
        catch (Exception ex) { Log("bench write failed: " + ex.Message); }
    }

    static double Pct(long[] sorted, double p)
    {
        int i = (int)Math.Ceiling(p * sorted.Length) - 1;
        if (i < 0) { i = 0; }
        if (i >= sorted.Length) { i = sorted.Length - 1; }
        return sorted[i];
    }

    // returns true when the key event should be swallowed
    bool Handle(int vk, bool up)
    {
        if (vk == FnVk)
        {
            benchKind = KindFnKey;
            if (!up)
            {
                if (!fnDown) { fnDown = true; fnUsed = false; fnDownAt = clock.ElapsedMilliseconds; }
                return true;
            }
            if (fnDown)
            {
                fnDown = false;
                if (!fnUsed && clock.ElapsedMilliseconds - fnDownAt < TapMs)
                {
                    Log("Fn tap -> context menu");
                    TapKey(VkApps);
                }
            }
            return true;
        }

        if (up)
        {
            bool handled = swallowUp.Remove(vk);
            if (handled) { benchKind = KindRelease; }
            return handled;
        }
        if (!fnDown) { return false; }

        fnUsed = true;
        ActionFn action;
        if (!map.TryGetValue(vk, out action)) { benchKind = KindFnUnmapped; return false; }

        bool repeat = !swallowUp.Add(vk);
        action(repeat);
        return true;
    }

    // ---------------- key output ----------------
    static void SendKey(int vk, bool up)
    {
        INPUT[] a = new INPUT[1];
        a[0].type = 1;   // INPUT_KEYBOARD
        a[0].u.ki.wVk = (ushort)vk;
        bool extended = (vk >= 0xAD && vk <= 0xB3);
        a[0].u.ki.dwFlags = (uint)((extended ? 1 : 0) | (up ? 2 : 0));
        SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
    }

    static void TapKey(int vk) { SendKey(vk, false); SendKey(vk, true); }

    void Press(int vk, bool autoRepeat, bool allowRepeat)
    {
        benchKind = (vk == 0xAE || vk == 0xAF) ? (autoRepeat ? KindVolumeRepeat : KindVolume) : KindMedia;
        if (autoRepeat && !allowRepeat) { return; }
        Log("press vk=0x" + vk.ToString("X2"));
        TapKey(vk);
    }

    // ---------------- brightness ----------------
    void Brightness(int delta)
    {
        benchKind = KindBrightness;
        long now = clock.ElapsedMilliseconds;
        if (now - lastBright < MinStepGapMs) { return; }
        lastBright = now;
        bool laptop = (GetAsyncKeyState(VkShift) & 0x8000) != 0;
        lock (qLock)
        {
            if (laptop) { pendingLaptop += delta; } else { pendingExternal += delta; }
        }
        wake.Set();
    }

    void WorkerLoop()
    {
        while (true)
        {
            wake.WaitOne();
            if (quit) { return; }
            int ext, lap;
            lock (qLock) { ext = pendingExternal; lap = pendingLaptop; pendingExternal = 0; pendingLaptop = 0; }
            if (ext != 0) { try { ApplyExternal(ext); } catch (Exception e) { Log("external brightness error: " + e.Message); } }
            if (lap != 0) { try { ApplyLaptop(lap); } catch (Exception e) { Log("laptop brightness error: " + e.Message); } }
        }
    }

    static int Clamp(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }

    // laptop panel: WMI
    void ApplyLaptop(int delta)
    {
        int cur = -1;
        using (ManagementObjectSearcher s = new ManagementObjectSearcher("root\\WMI", "SELECT CurrentBrightness FROM WmiMonitorBrightness"))
        {
            foreach (ManagementObject o in s.Get()) { cur = Convert.ToInt32(o["CurrentBrightness"]); break; }
        }
        if (cur < 0) { Log("laptop panel: no WMI brightness"); return; }
        int target = Clamp(cur + delta, 0, 100);
        using (ManagementObjectSearcher s = new ManagementObjectSearcher("root\\WMI", "SELECT * FROM WmiMonitorBrightnessMethods"))
        {
            foreach (ManagementObject o in s.Get()) { o.InvokeMethod("WmiSetBrightness", new object[] { (uint)0, (byte)target }); }
        }
        Log("laptop brightness " + cur + " -> " + target);
    }

    // external monitors: DDC/CI
    void ApplyExternal(int delta)
    {
        if (ddcNames == null) { ScanDdc(); }
        HashSet<string> names = ddcNames;
        if (names == null || names.Count == 0) { Log("no DDC/CI monitor with brightness control"); return; }
        EnumPhysical(
            delegate(string n) { return names.Contains(n); },
            delegate(string n, IntPtr h)
            {
                uint mn, cu, mx;
                if (!GetMonitorBrightness(h, out mn, out cu, out mx)) { Log(n + ": could not read brightness"); ddcNames = null; return; }
                int target = Clamp((int)cu + delta, (int)mn, (int)mx);
                if (!SetMonitorBrightness(h, (uint)target)) { Log(n + ": could not set brightness"); ddcNames = null; return; }
                Log(n + " brightness " + cu + " -> " + target);
            });
    }

    void ScanDdc()
    {
        HashSet<string> found = new HashSet<string>();
        EnumPhysical(
            delegate(string n) { return true; },
            delegate(string n, IntPtr h)
            {
                uint caps, temps;
                if (GetMonitorCapabilities(h, out caps, out temps) && (caps & 0x2) != 0) { found.Add(n); }
            });
        ddcNames = found;
        Log("DDC/CI brightness monitors: " + (found.Count == 0 ? "(none)" : string.Join(", ", new List<string>(found).ToArray())));
    }

    static string MonitorName(IntPtr mon)
    {
        IntPtr info = Marshal.AllocHGlobal(104);
        try
        {
            for (int i = 0; i < 104; i++) { Marshal.WriteByte(info, i, 0); }
            Marshal.WriteInt32(info, 0, 104);
            if (GetMonitorInfoW(mon, info)) { return Marshal.PtrToStringUni(new IntPtr(info.ToInt64() + 40)); }
            return "?";
        }
        finally { Marshal.FreeHGlobal(info); }
    }

    static void EnumPhysical(Func<string, bool> accept, Action<string, IntPtr> work)
    {
        List<IntPtr> mons = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero,
            delegate(IntPtr m, IntPtr d, IntPtr r, IntPtr x) { mons.Add(m); return true; }, IntPtr.Zero);

        foreach (IntPtr mon in mons)
        {
            string name = MonitorName(mon);
            if (!accept(name)) { continue; }
            uint n;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(mon, out n) || n == 0) { continue; }
            int stride = IntPtr.Size + 256;
            IntPtr arr = Marshal.AllocHGlobal((int)n * stride);
            bool opened = false;
            try
            {
                if (!GetPhysicalMonitorsFromHMONITOR(mon, n, arr)) { continue; }
                opened = true;
                for (int j = 0; j < n; j++) { work(name, Marshal.ReadIntPtr(arr, j * stride)); }
            }
            finally
            {
                if (opened) { DestroyPhysicalMonitors(n, arr); }
                Marshal.FreeHGlobal(arr);
            }
        }
    }
}
