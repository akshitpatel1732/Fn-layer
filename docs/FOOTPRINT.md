# Footprint

Fn Layer is meant to be light, and "light" is only worth saying if there are numbers behind it. This page
explains what is measured, how, and the rules for publishing the results.

## Why it matters here

The machine this was built for is an older laptop whose startup has slowed noticeably over the years, with
only a handful of startup items. Anything that runs at startup is noticed. So the
footprint is treated as a budget to be spent knowingly, not a vanity number: a tiny app that does not do its
job is no use, and a feature-rich one that slows the machine is no better.

## What is measured

| Measure | Why it matters | How |
|---------|----------------|-----|
| **Hook latency** (median, 95th and 99th percentile, slowest) | Every key you press passes through the keyboard hook. This is the cost you could actually feel. | `Measure-Footprint.ps1 -Bench` (the exe's `--bench` flag times only our own code, not other hooks in the chain) |
| **Working set and private working set** | The memory it holds while idle. | `Measure-Footprint.ps1` |
| **Idle CPU** | Should be effectively zero when no key is pressed. | `Measure-Footprint.ps1` |
| **Startup CPU time** | The work done just getting going. This is what lengthens boot when the app starts with Windows. | `Measure-Footprint.ps1` |
| **Handles and threads** | A rough sign of how much the app is holding on to. | `Measure-Footprint.ps1` |
| **Task Manager "Startup impact"** | Windows' own rating, once start-with-Windows exists. | Task Manager > Startup tab |

### The floor

A .NET Windows Forms tray app has a cost before any of our code runs: the runtime, the UI libraries and the
tray icon itself. `Measure-Footprint.ps1` builds a tiny app that only shows a tray icon, compiled the same
way, and measures it next to Fn Layer. The difference between the two is what Fn Layer itself adds, and it is
the number to watch as features land.

## Rules

1. **Measure before and after.** The first numbers are a baseline taken on the real target machine; no
   budget is set until they exist.
2. **Set the budget after the baseline,** not before, and write it down here.
3. **Re-measure every release** and compare against the budget. A release that breaks the budget says why.
4. **Quote numbers only for released versions,** with the machine, Windows build and exe checksum they
   came from. The one exception is the baseline below, which is recorded (with its checksum) because it is
   the starting point everything else is compared with. Other development builds are not quoted.
5. **Features are allowed to cost something.** The settings window, for example, will be created when it is
   opened and released when it is closed, so its cost is paid only when you use it.

## How to run it

In Windows PowerShell (`powershell.exe`), from the repository folder, with Fn Layer exited from its tray icon:

```
powershell -ExecutionPolicy Bypass -File tools\Measure-Footprint.ps1
powershell -ExecutionPolicy Bypass -File tools\Measure-Footprint.ps1 -Bench
```

The first takes about 1.5 minutes and needs the machine left alone. The second asks you to type normally
for a minute or two, then exit from the tray. Both save a text file to the Desktop.

## Results

### Baseline: v0.1.0 plus the `--bench` flag (pre-release)

Measured 2026-12-07 on the laptop this project was built for: Acer Predator PT315-51, Intel Core i7-9750H,
23.8 GB RAM, Windows 10 Education 22H2 (build 19045). Exe SHA-256
`32491B4D8326CFB8107C2E737EF3C63E22E39EA786C489F7F093EE14F4E629AE`, 18 KB.

**Conditions:** a normal working session, not a clean lab, and a single run of each test.
- *Idle test:* several windows open across three screens and a YouTube tab playing music in the background,
  hands off the keyboard.
- *Hook test:* the same setup, plus Notepad open to type into, and some Fn combinations including holding
  Fn with volume up and down.

That is the situation the app has to live in, so it is kept as the baseline.

**Idle** (60 s of samples after 15 s to start and settle):

| | Empty tray app (floor) | Fn Layer | Fn Layer adds |
|---|---|---|---|
| Startup CPU time (first 5 s) | 47 ms | 109 ms | +62 ms |
| Working set (what Task Manager's details view can show) | 17.6 MB | 25.6 MB | +8.0 MB |
| Private working set (what Task Manager's main view shows) | 3.3 MB | 4.5 MB | +1.2 MB |
| Handles / threads | 236 / 5 | 252 / 7 | +16 / +2 |
| Idle CPU (share of one core) | 0 % | 0 % | none measurable |

**Hook latency** (798 key events from normal typing plus some Fn combinations; time inside our own hook code):

| Median | Mean | 95th percentile | 99th percentile | Slowest |
|---|---|---|---|---|
| 0.4 us | 15.3 us | 8.0 us | 574 us | 1.1 ms |

How to read it:

- The median key costs well under a microsecond. The mean is pulled up by a few slow events, which is why
  the median and percentiles are reported instead.
- The slowest event is 1.1 ms. Windows gives a keyboard hook a timeout measured in hundreds of
  milliseconds (about 300 ms by default, as far as I know), so the margin is large, and 1 ms is far below
  anything a person can feel while typing.
- The slow tail is probably one-time work (first-run compilation of each code path) and Fn actions, which
  send other keys from inside the hook. Holding Fn with volume up and down sends a stream of those through
  key repeat. This single run could not separate the two, so `--bench` now reports each kind of event on
  its own (typing, Fn key, volume, media, brightness and so on), with the first event of each kind listed
  separately. The numbers above are from the earlier all-events version.
- The bench run ended with a peak working set of 31.4 MB. That is higher than idle because it includes
  actually using brightness (which loads the WMI and monitor libraries) and the bench's own timing buffer.
  The idle test never touches brightness, so real use sits between the two figures.
- "Private memory" in the bench file is committed memory, a different measure from private working set.
  Do not compare them.

### Proposed budget for v0.2 (for Akshit to confirm or change)

Chosen with room for the settings file, self-install check and tray menu, but not for waste. A release that
exceeds a line says why in its notes.

| Measure | Baseline | Budget |
|---|---|---|
| Hook latency, median | 0.4 us | 5 us or less |
| Hook latency, 99th percentile / slowest | 574 us / 1.1 ms | 1 ms / 5 ms or less |
| Idle CPU | 0 % | no measurable use |
| Startup CPU time (this is what start-with-Windows adds at boot) | 109 ms | 200 ms or less |
| Private working set, tray only | 4.5 MB | 8 MB or less |
| Working set, tray only | 25.6 MB | 30 MB or less |
| Start-up launch path | n/a | does no install work: only checks that it is already installed |
| Settings window | not built yet | budget set when it exists; must be released when closed |
