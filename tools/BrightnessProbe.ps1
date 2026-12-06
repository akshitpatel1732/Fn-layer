# BrightnessProbe.ps1
# Step 3 feasibility check: can software on top of Windows change brightness on
#   (1) the laptop panel (WMI), and
#   (2) the external monitor (DDC/CI via the Windows Monitor Configuration API)?
#
# Default run is READ-ONLY (it only reads current brightness values).
# With -Test it nudges brightness by 10 for about 2 seconds, then restores it.
#
# Run in Windows PowerShell (the blue powershell.exe, not pwsh):
#   powershell -ExecutionPolicy Bypass -File .\BrightnessProbe.ps1
#   powershell -ExecutionPolicy Bypass -File .\BrightnessProbe.ps1 -Test
#
# Output is also saved to brightness_probe.txt on your Desktop.

param([switch]$Test)

if ($PSVersionTable.PSEdition -eq 'Core') {
    Write-Host "Please run this in Windows PowerShell (powershell.exe), not pwsh."
    return
}

$out = New-Object System.Collections.ArrayList
function Say([string]$s) { Write-Host $s; [void]$out.Add($s) }

$src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

public static class DdcProbe
{
    delegate bool MonitorEnumProc(IntPtr hMon, IntPtr hdc, IntPtr rect, IntPtr data);

    [DllImport("user32.dll")] static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc proc, IntPtr data);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfoW(IntPtr hMon, IntPtr info);
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMon, out uint count);
    [DllImport("dxva2.dll")] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMon, uint count, IntPtr array);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitors(uint count, IntPtr array);
    [DllImport("dxva2.dll")] static extern bool GetMonitorCapabilities(IntPtr h, out uint caps, out uint temps);
    [DllImport("dxva2.dll")] static extern bool GetMonitorBrightness(IntPtr h, out uint min, out uint cur, out uint max);
    [DllImport("dxva2.dll")] static extern bool SetMonitorBrightness(IntPtr h, uint level);

    public static string[] Run(bool test)
    {
        List<string> o = new List<string>();
        List<IntPtr> mons = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero,
            delegate(IntPtr m, IntPtr d, IntPtr r, IntPtr x) { mons.Add(m); return true; }, IntPtr.Zero);
        o.Add("  display outputs found: " + mons.Count);

        int idx = 0;
        foreach (IntPtr mon in mons)
        {
            idx++;
            string dev = "?";
            bool primary = false;
            IntPtr info = Marshal.AllocHGlobal(104);
            try
            {
                for (int i = 0; i < 104; i++) { Marshal.WriteByte(info, i, 0); }
                Marshal.WriteInt32(info, 0, 104);
                if (GetMonitorInfoW(mon, info))
                {
                    primary = (Marshal.ReadInt32(info, 36) & 1) != 0;
                    dev = Marshal.PtrToStringUni(new IntPtr(info.ToInt64() + 40));
                }
            }
            finally { Marshal.FreeHGlobal(info); }
            o.Add(string.Format("  [{0}] {1}{2}", idx, dev, primary ? " (primary)" : ""));

            uint n;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(mon, out n) || n == 0)
            {
                o.Add("      no physical monitor handle (DDC/CI not reachable)");
                continue;
            }

            int stride = IntPtr.Size + 256;
            IntPtr arr = Marshal.AllocHGlobal((int)n * stride);
            bool opened = false;
            try
            {
                if (!GetPhysicalMonitorsFromHMONITOR(mon, n, arr))
                {
                    o.Add("      could not open physical monitor");
                    continue;
                }
                opened = true;
                for (int j = 0; j < n; j++)
                {
                    IntPtr h = Marshal.ReadIntPtr(arr, j * stride);
                    string desc = Marshal.PtrToStringUni(new IntPtr(arr.ToInt64() + j * stride + IntPtr.Size));
                    o.Add("      monitor: " + desc);

                    uint caps, temps;
                    if (!GetMonitorCapabilities(h, out caps, out temps))
                    {
                        o.Add("      DDC/CI: not supported or not responding");
                        continue;
                    }
                    bool hasB = (caps & 0x2) != 0;
                    o.Add("      DDC/CI: yes   brightness control: " + (hasB ? "yes" : "no"));
                    if (!hasB) { continue; }

                    uint mn, cu, mx;
                    if (!GetMonitorBrightness(h, out mn, out cu, out mx))
                    {
                        o.Add("      could not read brightness");
                        continue;
                    }
                    o.Add(string.Format("      brightness: current {0}  (min {1}, max {2})", cu, mn, mx));

                    if (test)
                    {
                        uint nw = (cu + 10 <= mx) ? cu + 10 : (cu >= mn + 10 ? cu - 10 : cu);
                        o.Add(string.Format("      TEST: setting {0}, then restoring {1}", nw, cu));
                        bool ok1 = SetMonitorBrightness(h, nw);
                        Thread.Sleep(2000);
                        bool ok2 = SetMonitorBrightness(h, cu);
                        o.Add("      TEST: set " + (ok1 ? "ok" : "FAILED") + ", restore " + (ok2 ? "ok" : "FAILED"));
                    }
                }
            }
            finally
            {
                if (opened) { DestroyPhysicalMonitors(n, arr); }
                Marshal.FreeHGlobal(arr);
            }
        }
        return o.ToArray();
    }
}
'@

function Set-WmiBrightness([int]$value) {
    $m = Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods
    $m | Invoke-CimMethod -MethodName WmiSetBrightness -Arguments @{ Timeout = [uint32]0; Brightness = [byte]$value } | Out-Null
}

Add-Type -TypeDefinition $src

Say ("BrightnessProbe  " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + "   test mode: " + [bool]$Test)
Say ""
Say "== 1. Laptop panel via WMI =="
try {
    $items = @(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness -ErrorAction Stop)
    if ($items.Count -eq 0) { Say "  no WMI brightness instance (no controllable internal panel)" }
    foreach ($x in $items) {
        $lv = @($x.Level)
        $mn = ($lv | Measure-Object -Minimum).Minimum
        $mx = ($lv | Measure-Object -Maximum).Maximum
        Say ("  instance: " + $x.InstanceName)
        Say ("  current: {0}   supported levels: {1} (min {2}, max {3})" -f $x.CurrentBrightness, $lv.Count, $mn, $mx)
        if ($Test) {
            $cur = [int]$x.CurrentBrightness
            $new = if ($cur -le 90) { $cur + 10 } else { $cur - 10 }
            Say ("  TEST: setting {0}, then restoring {1}" -f $new, $cur)
            try {
                Set-WmiBrightness $new
                Start-Sleep -Milliseconds 2000
                Set-WmiBrightness $cur
                Say "  TEST: done"
            } catch { Say ("  TEST: FAILED - " + $_.Exception.Message) }
        }
    }
} catch {
    Say ("  not available: " + $_.Exception.Message)
}

Say ""
Say "== 2. All displays via DDC/CI (Monitor Configuration API) =="
try {
    foreach ($l in [DdcProbe]::Run([bool]$Test)) { Say $l }
} catch {
    Say ("  failed: " + $_.Exception.Message)
}

$path = Join-Path ([Environment]::GetFolderPath('Desktop')) 'brightness_probe.txt'
$out | Set-Content -Path $path -Encoding UTF8
Say ""
Say ("Saved: " + $path)
