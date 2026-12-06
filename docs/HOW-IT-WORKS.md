# How it works

## Overview

```mermaid
flowchart LR
    K[Apple keyboard] -->|F19 down/up, F-keys| W[Windows keyboard stack]
    W --> H["FnLayer<br/>low-level keyboard hook"]
    H -->|Fn not held| P[pass through unchanged]
    H -->|Fn held + mapped key| A{action}
    A -->|volume / media| S["SendInput<br/>(injected key)"]
    A -->|brightness| Q[queue]
    Q --> T[worker thread]
    T -->|Shift held| M[WMI<br/>laptop panel]
    T -->|otherwise| D["DDC/CI<br/>external monitors"]
```

The program is one process with a tray icon, a keyboard hook on the UI thread, and one background worker
for brightness. Everything is in [`src/FnLayer.cs`](../src/FnLayer.cs).

## The Fn state machine

The hook sees every physical key event. Events that Windows marks as *injected* (the
`LLKHF_INJECTED` flag) are ignored. That stops the program reacting to its own output, and to keys
injected by other tools.

| Event | What happens |
|-------|--------------|
| F19 down (first time) | Fn becomes "held", the "used" flag is cleared, the time is noted. The key is swallowed. |
| F19 down (auto-repeat) | Swallowed, no state change. |
| Another key down, Fn held | The "used" flag is set. If the key is in the map, its action runs and the key is swallowed. If not, it passes through unchanged. |
| Mapped key up | Swallowed (the program remembers which keys it swallowed on the way down, so the up is swallowed even if Fn was released first). |
| F19 up | Fn is released. If nothing else was pressed and it was held under 400 ms, a Context Menu key press is sent (the "tap"). The key is swallowed. |

Volume down/up allow auto-repeat so holding the key keeps going. Mute and the transport keys ignore
repeats so one press is one action.

## Output

- **Volume and media:** `SendInput` with the standard virtual-key codes (volume up/down/mute,
  previous/next/play-pause). From Windows' point of view this is indistinguishable from a media key
  on a laptop, and the normal volume flyout should appear.
- **Brightness:** there is no key code to send, so it calls the display APIs directly.

## Brightness

Slow calls must never run inside the hook, because Windows gives low-level hooks only a short time to
return. The hook therefore only adds a step to a pending counter and wakes a worker thread. If several
steps arrive before the worker runs, they are added together and applied in one change.

- **Laptop panel (Shift held):** the WMI classes `WmiMonitorBrightness` (read) and
  `WmiMonitorBrightnessMethods.WmiSetBrightness` (write). These are what the Windows brightness slider
  ultimately uses for internal panels; levels run 0-100. See Microsoft's
  [panel brightness notes](https://learn.microsoft.com/en-ca/windows-hardware/drivers/display/supporting-brightness-controls-on-integrated-display-panels)
  and the [WmiSetBrightness reference](https://learn.microsoft.com/en-us/windows/win32/wmicoreprov/wmisetbrightness-method-in-class-wmimonitorbrightnessmethods).
- **External monitors (default):** the Windows [Monitor Configuration API](https://learn.microsoft.com/en-us/windows/win32/monitor/monitor-configuration)
  (`GetMonitorBrightness` / `SetMonitorBrightness` in `dxva2.dll`), which sends DDC/CI commands over
  the video cable. [`GetMonitorCapabilities`](https://learn.microsoft.com/windows/win32/api/highlevelmonitorconfigurationapi/nf-highlevelmonitorconfigurationapi-getmonitorcapabilities)
  fails for monitors without DDC/CI.
- **Discovery is cached.** On first use the program asks each display whether it supports DDC/CI
  brightness and remembers the ones that answer, because probing a display that does not answer can be
  slow. The cache is cleared when the display configuration changes, or when a read or write fails.

## Design decisions

**Why F19 swallows both down and up.** If the up event leaked through, applications would see a stray F19
release, and the tap logic would have no clean place to run.

**Why a stand-in key instead of reading the real Fn.** The real Fn is invisible to user-mode code (see
[FINDINGS](FINDINGS.md)). Reaching it needs a kernel filter driver or taking over the USB interface; both
were rejected in the [rationale](RATIONALE.md).

**Why no device filtering.** The hook fires a few milliseconds *before* the raw-input event that
identifies which keyboard sent the key, so the hook cannot know the source device. It does not need to:
F19 does not exist on the laptop keyboard, so only the Apple keyboard can start a Fn press.

**Why `SendInput` keys are marked extended.** Media keys are extended keys in the keyboard model, so the
volume/media codes are sent with the extended flag.

**Why a single source file and C# 5.** The build uses the compiler that ships with Windows, which
supports C# 5. That keeps the build dependency-free and the code easy to audit. Newer language features
are intentionally avoided. See [CONTRIBUTING](../CONTRIBUTING.md).

## Known limits of the design

- If another tool's keyboard hook sits *above* this one in the hook chain and remaps F19 first, this
  program never sees F19. Hooks are called most-recently-installed first.
- The brightness step and tap threshold are constants, not settings (yet).
- Only monitors that answer DDC/CI are controlled. Others are silently skipped.
