<#
.SYNOPSIS
  Measures what Fn Layer costs to run, so "lightweight" has numbers behind it.

.DESCRIPTION
  Works on Windows PowerShell 5.1 (the one that ships with Windows 10). It does not change anything on
  the system: it starts the exe, watches it, and stops it again.

  Two modes:

  1. Idle footprint (default)
     Starts the exe, lets it settle, then samples it for -Seconds and reports memory, handles, threads,
     idle CPU and the CPU time spent just starting up. By default it also builds and measures a tiny
     "floor" app (an empty tray icon, compiled the same way) so you can see how much of the cost is the
     .NET runtime itself and how much is Fn Layer. Use -NoFloor to skip that.

  2. Hook latency (-Bench)
     Starts the exe with --bench. You type normally for a minute or two and press some Fn combinations,
     then exit Fn Layer from the tray icon. The exe writes how long its keyboard hook held each key
     event, and this script prints it. This is the number that matters most, because every key you
     press goes through the hook.

  Run each mode on the machine you actually care about (an old laptop is a better test than a fast one).
  Close other heavy apps first and leave the machine alone while the idle test runs.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\Measure-Footprint.ps1
  powershell -ExecutionPolicy Bypass -File tools\Measure-Footprint.ps1 -Bench
  powershell -ExecutionPolicy Bypass -File tools\Measure-Footprint.ps1 -Exe C:\path\to\FnLayer.exe -Seconds 120

  Results are printed and saved to your Desktop as footprint_<label>.txt.
#>
[CmdletBinding()]
param(
    [string]$Exe = '',
    [int]$Seconds = 60,
    [switch]$Bench,
    [switch]$NoFloor,
    [string]$Label = ''
)

$ErrorActionPreference = 'Stop'

# Work out where this script lives. Done here, not in the param() defaults, because $PSScriptRoot is not
# reliably filled in at that point on every launch method. Falls back to the invocation path.
$here = $PSScriptRoot
if ([string]::IsNullOrEmpty($here)) { $here = Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrEmpty($here)) { $here = (Get-Location).Path }
if ($Exe -eq '') { $Exe = Join-Path (Split-Path -Parent $here) 'bin\FnLayer.exe' }

if (-not (Test-Path $Exe)) {
    Write-Host "Could not find $Exe"
    Write-Host "Build it first (build\Build-FnLayer.ps1) or pass -Exe with the path to FnLayer.exe."
    exit 1
}
$Exe = (Resolve-Path $Exe).Path

# Only one Fn Layer can run at a time (it uses a single-instance lock), so a copy that is already
# running would make the measured one quit straight away.
if (Get-Process -Name 'FnLayer' -ErrorAction SilentlyContinue) {
    Write-Host "Fn Layer is already running. Exit it from its tray icon first, then run this again."
    exit 1
}

$outLines = New-Object System.Collections.Generic.List[string]
function Out-Both([string]$text) {
    Write-Host $text
    $outLines.Add($text) | Out-Null
}

# ---------- machine details (so numbers can be compared fairly) ----------
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$bytes = (Get-Item $Exe).Length
$hash = (Get-FileHash $Exe -Algorithm SHA256).Hash
if ($Label -eq '') { $Label = (Get-Date -Format 'yyyyMMdd-HHmm') }

Out-Both "Fn Layer footprint ($Label)"
Out-Both ("Date:      " + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
Out-Both ("Machine:   " + $cpu.Name.Trim() + ", " + [math]::Round($os.TotalVisibleMemorySize / 1MB, 1) + " GB RAM")
Out-Both ("Windows:   " + $os.Caption.Trim() + " build " + $os.BuildNumber)
Out-Both ("Exe:       " + $Exe)
Out-Both ("Size:      " + [math]::Round($bytes / 1KB, 1) + " KB")
Out-Both ("SHA-256:   " + $hash)
Out-Both ""

# ---------- hook latency mode ----------
if ($Bench) {
    $benchFile = Join-Path $env:TEMP 'FnLayer-bench.txt'
    Remove-Item $benchFile -ErrorAction SilentlyContinue

    Write-Host "Starting Fn Layer in bench mode."
    Write-Host "Now use the keyboard normally for 1-2 minutes: type something, and try some Fn combinations"
    Write-Host "(volume, brightness). When you are done, right-click the tray icon and choose Exit."
    $p = Start-Process -FilePath $Exe -ArgumentList '--bench' -PassThru
    $p.WaitForExit()

    if (-not (Test-Path $benchFile)) {
        Write-Host "No bench file was written. Did Fn Layer exit normally (tray icon > Exit)?"
        exit 1
    }
    Out-Both "Hook latency"
    foreach ($line in (Get-Content $benchFile)) { Out-Both ("  " + $line) }
    $name = Join-Path ([Environment]::GetFolderPath('Desktop')) ("footprint_" + $Label + "_bench.txt")
    $outLines | Set-Content -Path $name -Encoding UTF8
    Write-Host ""
    Write-Host "Saved to $name"
    exit 0
}

# ---------- idle footprint ----------
function Measure-App([string]$path, [string]$name, [int]$seconds) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $path -PassThru
    Start-Sleep -Seconds 5
    $p.Refresh()
    if ($p.HasExited) { throw "$name exited early. Is another copy already running?" }

    # CPU time used just getting started (runtime load, JIT, creating the tray icon and hook)
    $startupCpuMs = [math]::Round($p.TotalProcessorTime.TotalMilliseconds)

    # let it settle, then sample once a second
    Start-Sleep -Seconds 10
    $p.Refresh()
    $cpu0 = $p.TotalProcessorTime.TotalSeconds
    $t0 = [System.Diagnostics.Stopwatch]::StartNew()
    $ws = New-Object System.Collections.Generic.List[double]
    $handles = 0; $threads = 0
    for ($i = 0; $i -lt $seconds; $i++) {
        Start-Sleep -Seconds 1
        $p.Refresh()
        $ws.Add($p.WorkingSet64 / 1MB)
        $handles = $p.HandleCount
        $threads = $p.Threads.Count
    }
    $cpuUsed = $p.TotalProcessorTime.TotalSeconds - $cpu0
    $wall = $t0.Elapsed.TotalSeconds
    $coreCount = [Environment]::ProcessorCount
    $cpuOfOneCore = 100.0 * $cpuUsed / $wall

    $private = $null
    try {
        $perf = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -Filter ("IDProcess=" + $p.Id)
        if ($perf) { $private = [math]::Round($perf.WorkingSetPrivate / 1MB, 1) }
    } catch { }

    $result = [pscustomobject]@{
        Name         = $name
        StartupCpuMs = $startupCpuMs
        WorkingSetMB = [math]::Round(($ws | Measure-Object -Average).Average, 1)
        WorkingSetMax= [math]::Round(($ws | Measure-Object -Maximum).Maximum, 1)
        PrivateMB    = $private
        Handles      = $handles
        Threads      = $threads
        IdleCpuPct   = [math]::Round($cpuOfOneCore, 3)
        Cores        = $coreCount
    }
    try { $p.Kill(); $p.WaitForExit(3000) | Out-Null } catch { }
    return $result
}

# A tiny app that only shows a tray icon, built the same way. It is the cost of "a .NET tray app" before
# any Fn Layer code exists, so the difference is what Fn Layer itself adds.
function Build-Floor() {
    $csc = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) { return $null }
    $dir = Join-Path $env:TEMP 'FnLayerFloor'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $src = Join-Path $dir 'Floor.cs'
    $exe = Join-Path $dir 'Floor.exe'
    $code = @'
using System;
using System.Drawing;
using System.Windows.Forms;
static class Floor {
    [STAThread]
    static void Main() {
        Application.EnableVisualStyles();
        NotifyIcon n = new NotifyIcon();
        n.Icon = SystemIcons.Application;
        n.Visible = true;
        Application.Run();
    }
}
'@
    Set-Content -Path $src -Value $code -Encoding ASCII
    & $csc /nologo /target:winexe /optimize+ "/out:$exe" /r:System.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll $src | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe)) { return $null }
    return $exe
}

Write-Host "Idle test: about $($Seconds + 15) seconds per app. Please leave the machine alone."
Write-Host ""

$rows = @()
$floorExe = $null
if (-not $NoFloor) {
    try { $floorExe = Build-Floor } catch { $floorExe = $null }
    if ($floorExe) {
        Write-Host "Measuring the floor (empty tray app)..."
        $rows += Measure-App $floorExe 'Floor (empty tray app)' $Seconds
    } else {
        Write-Host "Could not build the floor app; skipping it."
    }
}
Write-Host "Measuring Fn Layer..."
$rows += Measure-App $Exe 'Fn Layer' $Seconds

Out-Both ("Idle test: 5 s to start, 10 s to settle, then " + $Seconds + " s of samples")
Out-Both ""
foreach ($r in $rows) {
    Out-Both $r.Name
    Out-Both ("  Startup CPU time (first 5 s):  " + $r.StartupCpuMs + " ms")
    Out-Both ("  Working set, average / max:    " + $r.WorkingSetMB + " / " + $r.WorkingSetMax + " MB")
    if ($r.PrivateMB -ne $null) { Out-Both ("  Private working set:           " + $r.PrivateMB + " MB") }
    Out-Both ("  Handles / threads:             " + $r.Handles + " / " + $r.Threads)
    Out-Both ("  Idle CPU (share of one core):  " + $r.IdleCpuPct + " %  (machine has " + $r.Cores + " logical cores)")
    Out-Both ""
}
Out-Both "Not measured here: hook latency (run again with -Bench) and Task Manager's Startup impact"
Out-Both "(Task Manager > Startup, once the app is set to start with Windows)."

$name = Join-Path ([Environment]::GetFolderPath('Desktop')) ("footprint_" + $Label + ".txt")
$outLines | Set-Content -Path $name -Encoding UTF8
Write-Host ""
Write-Host "Saved to $name"
