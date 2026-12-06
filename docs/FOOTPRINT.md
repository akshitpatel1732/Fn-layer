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
4. **Publish numbers only for released versions,** with the machine, Windows build and exe checksum they
   came from. Development builds are not quoted.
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

No published numbers yet. The first baseline (v0.1.0 plus the `--bench` flag, on the original laptop) goes
here once it has been measured, followed by the budget it implies.
