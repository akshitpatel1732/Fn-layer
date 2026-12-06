<#
.SYNOPSIS
  Lists every way Windows can number your displays, so we can find out which one matches the big
  numbers 1, 2, 3 that "Identify" shows in Settings > System > Display.

.DESCRIPTION
  Read-only: it changes nothing. Works on Windows PowerShell 5.1.

  The Identify numbers are not the same as the \\.\DISPLAYn names, and Windows does not document how it
  picks them. This tool prints each display with every candidate number side by side (the order the
  display-config API returns, the order EnumDisplayMonitors returns, left-to-right position, the
  adapter order, and so on). Compare the table with what Identify shows on each physical screen and the
  matching column is the one Fn Layer should use for "Fn + number + brightness".

  What to do:
    1. Run this script.
    2. Open Settings > System > Display and click Identify. Note which number appears on which screen
       (for example: "1 = laptop screen, 2 = Dell in front, 3 = Philips on the right").
    3. Send the saved file (Desktop\display_probe.txt) and your notes.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\DisplayProbe.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class DisplayProbeNative
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DISPLAY_DEVICE
    {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
        public int StateFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string device, uint index, ref DISPLAY_DEVICE dd, uint flags);
    [DllImport("user32.dll")]
    static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")]
    static extern int QueryDisplayConfig(uint flags, ref uint paths, IntPtr pathBuf, ref uint modes, IntPtr modeBuf, IntPtr topology);
    [DllImport("user32.dll")]
    static extern int DisplayConfigGetDeviceInfo(IntPtr packet);
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();

    const uint QDC_ONLY_ACTIVE_PATHS = 2;
    const int PathInfoSize = 72;   // DISPLAYCONFIG_PATH_INFO
    const int ModeInfoSize = 64;   // DISPLAYCONFIG_MODE_INFO

    static IntPtr Zeroed(int size)
    {
        IntPtr p = Marshal.AllocHGlobal(size);
        Marshal.Copy(new byte[size], 0, p, size);
        return p;
    }

    static IntPtr At(IntPtr p, int offset) { return new IntPtr(p.ToInt64() + offset); }

    // Adapters and the monitors attached to each, in the order EnumDisplayDevices returns them.
    // Columns: adapter#, adapter name, adapter description, adapter flags, monitor#, monitor description, monitor id
    public static List<string[]> Adapters()
    {
        List<string[]> rows = new List<string[]>();
        for (uint i = 0; i < 32; i++)
        {
            DISPLAY_DEVICE a = new DISPLAY_DEVICE();
            a.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
            if (!EnumDisplayDevices(null, i, ref a, 0)) { break; }
            bool anyMonitor = false;
            for (uint j = 0; j < 32; j++)
            {
                DISPLAY_DEVICE m = new DISPLAY_DEVICE();
                m.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
                if (!EnumDisplayDevices(a.DeviceName, j, ref m, 0)) { break; }
                anyMonitor = true;
                rows.Add(new string[] { (i + 1).ToString(), a.DeviceName, a.DeviceString, "0x" + a.StateFlags.ToString("X"),
                                        (j + 1).ToString(), m.DeviceString, m.DeviceID });
            }
            if (!anyMonitor)
            {
                rows.Add(new string[] { (i + 1).ToString(), a.DeviceName, a.DeviceString, "0x" + a.StateFlags.ToString("X"), "-", "(no monitor)", "" });
            }
        }
        return rows;
    }

    // Active display paths in the order the display-config API returns them.
    // Columns: path#, source id, target id, GDI name, friendly name, connector instance, device path
    public static List<string[]> Paths()
    {
        List<string[]> rows = new List<string[]>();
        uint np, nm;
        if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, out np, out nm) != 0) { return rows; }
        IntPtr pb = Zeroed((int)np * PathInfoSize);
        IntPtr mb = Zeroed((int)nm * ModeInfoSize);
        try
        {
            if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, ref np, pb, ref nm, mb, IntPtr.Zero) != 0) { return rows; }
            for (int i = 0; i < (int)np; i++)
            {
                int o = i * PathInfoSize;
                int srcLow = Marshal.ReadInt32(pb, o);
                int srcHigh = Marshal.ReadInt32(pb, o + 4);
                uint srcId = (uint)Marshal.ReadInt32(pb, o + 8);
                int tgtLow = Marshal.ReadInt32(pb, o + 20);
                int tgtHigh = Marshal.ReadInt32(pb, o + 24);
                uint tgtId = (uint)Marshal.ReadInt32(pb, o + 28);

                string gdi = SourceName(srcLow, srcHigh, srcId);
                string friendly, devicePath, connector;
                TargetName(tgtLow, tgtHigh, tgtId, out friendly, out devicePath, out connector);
                rows.Add(new string[] { (i + 1).ToString(), srcId.ToString(), tgtId.ToString(), gdi, friendly, connector, devicePath });
            }
        }
        finally { Marshal.FreeHGlobal(pb); Marshal.FreeHGlobal(mb); }
        return rows;
    }

    static string SourceName(int low, int high, uint id)
    {
        const int size = 84;   // DISPLAYCONFIG_SOURCE_DEVICE_NAME
        IntPtr p = Zeroed(size);
        try
        {
            Marshal.WriteInt32(p, 0, 1);       // DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME
            Marshal.WriteInt32(p, 4, size);
            Marshal.WriteInt32(p, 8, low);
            Marshal.WriteInt32(p, 12, high);
            Marshal.WriteInt32(p, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(p) != 0) { return "?"; }
            return Marshal.PtrToStringUni(At(p, 20));
        }
        finally { Marshal.FreeHGlobal(p); }
    }

    static void TargetName(int low, int high, uint id, out string friendly, out string devicePath, out string connector)
    {
        const int size = 420;   // DISPLAYCONFIG_TARGET_DEVICE_NAME
        IntPtr p = Zeroed(size);
        friendly = "?"; devicePath = ""; connector = "";
        try
        {
            Marshal.WriteInt32(p, 0, 2);       // DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME
            Marshal.WriteInt32(p, 4, size);
            Marshal.WriteInt32(p, 8, low);
            Marshal.WriteInt32(p, 12, high);
            Marshal.WriteInt32(p, 16, (int)id);
            if (DisplayConfigGetDeviceInfo(p) != 0) { return; }
            connector = ((uint)Marshal.ReadInt32(p, 32)).ToString();
            friendly = Marshal.PtrToStringUni(At(p, 36));
            devicePath = Marshal.PtrToStringUni(At(p, 164));
            if (string.IsNullOrEmpty(friendly)) { friendly = "(no name reported)"; }
        }
        finally { Marshal.FreeHGlobal(p); }
    }
}
'@

# Without this the process is DPI-virtualised and sizes/positions are scaled.
[void][DisplayProbeNative]::SetProcessDPIAware()

$lines = New-Object System.Collections.Generic.List[string]
function Out-Both([string]$text) {
    Write-Host $text
    $lines.Add($text) | Out-Null
}

# ---- gather ----
$screens = [System.Windows.Forms.Screen]::AllScreens          # EnumDisplayMonitors order
$byX = $screens | Sort-Object { $_.Bounds.X }, { $_.Bounds.Y }  # left-to-right order
$paths = [DisplayProbeNative]::Paths()
$adapters = [DisplayProbeNative]::Adapters()

function Screen-Index([string]$gdi) {
    for ($i = 0; $i -lt $screens.Count; $i++) { if ($screens[$i].DeviceName -eq $gdi) { return $i } }
    return -1
}
function Left-Rank([string]$gdi) {
    for ($i = 0; $i -lt $byX.Count; $i++) { if ($byX[$i].DeviceName -eq $gdi) { return ($i + 1) } }
    return '?'
}

Out-Both "Fn Layer display probe"
Out-Both ("Date: " + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
$os = Get-CimInstance Win32_OperatingSystem
Out-Both ("Windows: " + $os.Caption.Trim() + " build " + $os.BuildNumber)
Out-Both ""

# ---- A: one row per active display, with every candidate number ----
Out-Both "A. Each active display, with every candidate number (compare with Identify)"
Out-Both "   path# = order from the display-config API;  enum# = order from EnumDisplayMonitors;"
Out-Both "   left# = rank by horizontal position;  GDI = the number in \\.\DISPLAYn"
Out-Both ""
$tableA = @()
foreach ($p in $paths) {
    $gdi = $p[3]
    $idx = Screen-Index $gdi
    $b = $null; $primary = ''
    if ($idx -ge 0) { $b = $screens[$idx].Bounds; $primary = $screens[$idx].Primary }
    $gdiNum = ''
    if ($gdi -match 'DISPLAY(\d+)') { $gdiNum = $Matches[1] }
    $size = ''
    if ($b) { $size = ($b.Width.ToString() + 'x' + $b.Height.ToString() + ' at ' + $b.X.ToString() + ',' + $b.Y.ToString()) }
    $row = [pscustomobject]@{
        'path#'    = $p[0]
        'enum#'    = $(if ($idx -ge 0) { $idx + 1 } else { '?' })
        'left#'    = Left-Rank $gdi
        'GDI'      = $gdiNum
        'src id'   = $p[1]
        'target id'= $p[2]
        'Primary'  = $primary
        'Name'     = $p[4]
        'Size and position' = $size
    }
    $tableA += $row
}
if ($tableA.Count -eq 0) { Out-Both "(the display-config API returned nothing)" }
else { Out-Both (($tableA | Format-Table -AutoSize | Out-String -Width 200).TrimEnd()) }
Out-Both ""

# ---- B: adapter order ----
Out-Both "B. Adapters and the monitors on them, in EnumDisplayDevices order"
Out-Both ""
$tableB = @()
foreach ($a in $adapters) {
    $tableB += [pscustomobject]@{
        'adapter#' = $a[0]; 'Adapter' = $a[1]; 'Flags' = $a[3]; 'mon#' = $a[4]; 'Monitor' = $a[5]; 'Monitor id' = $a[6]
    }
}
Out-Both (($tableB | Format-Table -AutoSize | Out-String -Width 250).TrimEnd())
Out-Both ""

# ---- C: WMI order ----
Out-Both "C. Monitors in WMI order (root\wmi, WmiMonitorID)"
Out-Both ""
try {
    $ids = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID)
    $n = 0
    $tableC = @()
    foreach ($m in $ids) {
        $n++
        $name = ''
        if ($m.UserFriendlyName) { $name = -join ([char[]]($m.UserFriendlyName | Where-Object { $_ -ne 0 })) }
        $tableC += [pscustomobject]@{ 'wmi#' = $n; 'Name' = $name; 'Instance' = $m.InstanceName }
    }
    if ($tableC.Count -eq 0) { Out-Both "(none reported)" }
    else { Out-Both (($tableC | Format-Table -AutoSize | Out-String -Width 250).TrimEnd()) }
} catch {
    Out-Both ("(could not read WMI monitor info: " + $_.Exception.Message + ")")
}
Out-Both ""

Out-Both "Next: Settings > System > Display > Identify, then note which number shows on which screen"
Out-Both "(for example: 1 = laptop, 2 = Dell in front, 3 = Philips). Send this file plus those notes."

$name = Join-Path ([Environment]::GetFolderPath('Desktop')) 'display_probe.txt'
$lines | Set-Content -Path $name -Encoding UTF8
Write-Host ""
Write-Host "Saved to $name"
