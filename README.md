# Fn Layer

[![build](https://github.com/akshitpatel1732/Fn-layer/actions/workflows/build.yml/badge.svg)](https://github.com/akshitpatel1732/Fn-layer/actions/workflows/build.yml)

A small, driver-free "Fn key" for Apple keyboards on Windows. Hold a spare key (F19 by default) and the
F-row becomes volume, media and brightness keys, the way the Fn layer works on a laptop or a Mac.

> **Status:** v0.1.0, early. Written for and tested on a single setup (see [Tested on](#tested-on)).
> Expect rough edges; see the [roadmap](docs/ROADMAP.md).

## Why I built this

I'm an IT person, and I like a problem more than I like a shortcut. This one was mine. I use an Apple
keyboard on a Windows PC: I've spent most of my life on laptops, and I'm used to low-profile chiclet keys.
I own a Razer Huntsman Mini and a Logitech G613 as well, and I still reach for this one.

The catch is that its Fn key does nothing on Windows. The keys are there and the function is there, but
it is locked behind an incompatibility, and I don't like leaving things that way.

Ready-made fixes exist. I wanted a different set of trade-offs: no driver, nothing heavy running in the
background (my laptop is over six years old and I care about its startup time), and code small enough
to read end to end. I was probably the only person this bothered, and I fixed it anyway.

I take the parts of the work I'm best at: finding the problem, working out what is really going on,
setting the constraints, testing on real hardware, and deciding what ships. Claude takes the part I'd
rather not specialise in, which is writing the code. The git history shows that split on purpose.

*Akshit*

## The problem

Plug an Apple keyboard into a Windows PC and the top row stops being useful:

- **Windows never sees the Fn key.** On the keyboard this was developed on, F1-F12 arrive as plain F-keys
  whether or not Fn is held, so "Fn + F12 = volume up" does nothing. Many other users report the same.
- **Brightness has no key code in Windows.** Laptops handle their brightness keys in firmware, so
  there is no signal to copy, and tools that only remap keys (PowerToys, registry scancode maps)
  cannot offer it.
- **Existing fixes make different trade-offs:** a kernel driver extracted from Boot Camp, a paid
  subscription utility, or general-purpose scripting tools. They are good at what they do; they just were
  not the trade-offs this project wanted. See [docs/RATIONALE.md](docs/RATIONALE.md) for the comparison.

Fn Layer takes a different route: promote a key Windows *can* see to act as Fn, and translate the
combinations in a small user-mode program using only documented Windows APIs.

## What it does

Hold **F19**, then press:

| Key | Action |
|-----|--------|
| F1 / F2 | Brightness down / up on external monitors (DDC/CI). Hold **Shift** to adjust the laptop panel instead (WMI). |
| F7 | Previous track |
| F8 | Play / pause |
| F9 | Next track |
| F10 | Mute |
| F11 / F12 | Volume down / up (repeats while held) |

Other behaviour:

- **Tap F19 alone** (under 400 ms, nothing else pressed) and it sends the Context Menu key.
- **Fn + an unmapped key** passes the key through unchanged, so Fn+A still types `a`.
- Brightness moves in steps of 5 (on a 0-100 scale); holding the key repeats at a limited rate.
- The tray icon has an **Enabled** toggle and **Exit**. Only one instance runs at a time.

The F19 choice is deliberate. Full-size Apple keyboards have F13-F19 and most laptop keyboards do not, so
anything bound to those keys can never fire from the laptop keyboard. To use a different key, change
`FnVk` at the top of `src/FnLayer.cs`.

## Quick start

Requirements: Windows 10 or 11. No admin rights and nothing to install; the build uses the C# compiler
that ships with Windows (.NET Framework 4.x).

1. Download or clone this repository.
2. Build:
   ```powershell
   powershell -ExecutionPolicy Bypass -File build\Build-FnLayer.ps1
   ```
3. Run `bin\FnLayer.exe`. A tray icon appears.
4. To start it at login, press `Win+R`, type `shell:startup`, and put a shortcut to `FnLayer.exe` there.
5. To quit, right-click the tray icon and choose **Exit**.

If you use **PowerToys Keyboard Manager**, remove any mapping on F19 first. See
[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#nothing-happens-when-i-hold-f19) for why.

## Tested on

| Part | Details |
|------|---------|
| OS | Windows 10 22H2 (build 19045) |
| Keyboard | Wired Apple keyboard, USB ID `05AC:0220`, with F13-F19 |
| External monitor | Dell C2422HE over DisplayPort (DDC/CI brightness works) |
| Laptop panel | Internal panel, brightness via WMI works |
| Not working | A second external monitor did not respond to DDC/CI (see [FINDINGS](docs/FINDINGS.md)) |

Other Apple keyboards, Windows 11 and other monitors are untested. Reports are welcome.

## Privacy and safety

- A low-level keyboard hook is the only way to do this, so the program *does* see every key press.
  It does not store or transmit them. It contains no network code, and `--log` records only the actions
  it takes (for example "press vk=0xAF" or "brightness 80 -> 85"), never typed text.
- It is one source file you can read in a few minutes: [src/FnLayer.cs](src/FnLayer.cs).
- No driver, no service, no admin rights. Closing the program removes the hook and everything reverts.
- The exe is unsigned, so Windows Defender or SmartScreen may complain. Building it yourself from the
  source is the intended way to use it.
- The brightness features send standard monitor commands (DDC/CI). Microsoft notes that some monitors
  implement that standard poorly, so try it on your own hardware first with the probe tool below.

## How this project is made

Fn Layer is a passion project, built by Akshit together with Claude (Anthropic's AI model). The git
history is meant to show who did what.

- **Akshit** finds the problem, sets the goals and constraints, decides what is in and out, runs every
  test on real hardware, and decides what ships.
- **Claude** investigates options, writes the code, the diagnostic tools and the documentation, and
  commits them. Those commits are authored as Claude and carry a `Co-Authored-By` trailer naming the model.

The investigation in [docs/FINDINGS.md](docs/FINDINGS.md) worked the same way: Claude wrote the diagnostic
tools, Akshit ran them on his own machines and sent back the logs, and the design followed from what they
showed. Claude cannot run Windows, so changes are checked by the CI build and by Akshit's testing on real
hardware. Treat the code like any other code you did not write: it is short, so read it before you run it.

## Diagnostic tools

They live in [`tools/`](tools/) and run in Windows PowerShell (`powershell.exe`, not `pwsh`):

| Tool | What it answers |
|------|-----------------|
| `FnLogger.ps1` | What does Windows actually receive from each keyboard? Logs raw and application-level key events per device. **It records everything you type while running; do not enter passwords.** |
| `BrightnessProbe.ps1` | Which displays accept software brightness control, via WMI (laptop panel) and DDC/CI (external)? Read-only by default; `-Test` nudges brightness by 10 for two seconds and restores it. |
| `DisplayProbe.ps1` | How does Windows number my displays? Read-only. Prints each display with every candidate number (display-config order, left-to-right, adapter order and more) to compare with the numbers shown by Settings > Display > Identify. |
| `Measure-Footprint.ps1` | What does Fn Layer cost to run? Memory, handles, idle CPU and startup work, compared with an empty tray app built the same way. With `-Bench` it also reports how long the keyboard hook holds each key event (durations only; no keys are recorded). See [docs/FOOTPRINT.md](docs/FOOTPRINT.md). |

## Documentation

- [Rationale](docs/RATIONALE.md): why this exists and the alternatives considered
- [How it works](docs/HOW-IT-WORKS.md): architecture and design decisions
- [Findings](docs/FINDINGS.md): the investigation and evidence behind the design
- [Footprint](docs/FOOTPRINT.md): how "lightweight" is measured, and the numbers
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Roadmap](docs/ROADMAP.md) and [Changelog](CHANGELOG.md)
- [Contributing](CONTRIBUTING.md)

## License

[MIT](LICENSE)
