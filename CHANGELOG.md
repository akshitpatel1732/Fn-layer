# Changelog

All notable changes to this project are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/) loosely while the project is pre-1.0.

## [Unreleased]

### Added
- `--bench` flag: times how long the keyboard hook holds each key event and writes a summary
  (median, 95th/99th percentile, slowest, memory) to `%TEMP%\FnLayer-bench.txt` on exit. Durations only; no
  keys are recorded. No change to behaviour without the flag.
- `tools/Measure-Footprint.ps1`: measures memory, handles, idle CPU and startup work against an empty tray
  app built the same way, and hook latency with `-Bench`.
- `docs/FOOTPRINT.md`: how the footprint is measured and the policy for publishing numbers.

- `tools/DisplayProbe.ps1`: read-only; lists every candidate numbering of the attached displays (display-config
  order, EnumDisplayMonitors order, left-to-right, adapter order, WMI order) so they can be compared with the
  numbers Windows' Identify shows. First step towards per-display brightness.

### Changed
- `--bench` now reports each kind of event separately (typing, our injected keys, the Fn key, volume, volume
  auto-repeat, media and mute, brightness), with the first event of each kind listed on its own.
- Documentation: added a first-person "Why I built this" section, named the project's roles
  (Akshit and Claude) explicitly, and reworded comparisons with other tools to describe trade-offs.

## [0.1.0] - 2026-12-06

First working version, tested on one setup (see [docs/FINDINGS.md](docs/FINDINGS.md)).

### Added
- Fn layer on F19: hold F19 and the F-row becomes media, volume and brightness keys.
- Volume down/up (F11/F12, repeats while held), mute (F10), previous/play-pause/next (F9/F8/F7).
- Brightness down/up (F1/F2) for external monitors over DDC/CI; hold Shift to adjust the laptop panel over WMI.
- Tap F19 alone (under 400 ms) to send the Context Menu key.
- Tray icon with an Enabled toggle and Exit; single-instance guard; optional `--log` debug log.
- Diagnostic tools: `tools/FnLogger.ps1` (what Windows receives from each keyboard) and
  `tools/BrightnessProbe.ps1` (which displays accept software brightness control).
- Build script using the C# compiler built into Windows, and a Windows CI build.
