# Rationale

## Problem statement

A full-size Apple keyboard is used on a Windows machine. On a laptop, holding Fn and pressing a key
changes volume or brightness. The same keyboard, with Fn held, does nothing useful on Windows. The goal
is to make the Apple keyboard's Fn combinations behave like the laptop's.

## Goals

- Fn + F-row gives volume, media and brightness, matching the laptop experience.
- **Light footprint:** add as little as possible to startup and background load. The machine this was built
  on is over six years old, and startup time matters to its owner. (This is a design goal, not yet a
  measured result; see the [roadmap](ROADMAP.md).)
- Apple keyboard only: the laptop's own keyboard must not be changed or disturbed.
- Small and auditable: one source file, readable in one sitting.
- Safe to run and easy to undo: no driver, no admin rights, closing the program reverts everything.
- Built from documented Windows APIs, with no third-party runtime dependencies.

## Constraints

These came from Akshit's preferences and shaped the design:

- No AutoHotkey and no PowerToys dependency.
- Nothing that relies on abandoned third-party projects.
- Low risk: a mistake must never leave the keyboard unusable.

## Alternatives considered

| Option | What it is | Why it did not fit this project |
|--------|-----------|-----------------------|
| Boot Camp keyboard driver | Apple's own Windows driver, which people [extract from the Boot Camp package](https://discussions.apple.com/thread/7142676) for non-Mac PCs | It is built for Boot Camp on [Intel-based Macs](https://support.apple.com/guide/bootcamp-control-panel/bcmp423a8bcd/6.1/mac/26), installs a keyboard filter driver, and has to be extracted by hand to use on a PC. |
| Magic Utilities | Commercial utilities for Apple devices on Windows | [Subscription pricing](https://alternativeto.net/software/magic-utilities/about) and proprietary. |
| WinAppleKey | Open-source driver for one model | [Supports only the A1644](https://github.com/LuisThiamNye/WinAppleKey), and is a kernel driver. |
| PowerToys Keyboard Manager | Microsoft's key and shortcut remapper | Shortcuts [must begin with a modifier key](https://learn.microsoft.com/windows/powertoys/keyboard-manager), so "hold F19, press F8" is not expressible. It has no brightness action, because brightness has no key code. |
| AutoHotkey / similar scripting | General-purpose remapping | Excluded by Akshit's constraints. |
| Registry scancode map | Built-in system-wide key remap | System-wide, so it would also change the laptop's keyboard, and it cannot see Fn. |
| Custom kernel filter driver | The approach Boot Camp itself takes: it can see the Fn flag before Windows drops it | Needs driver signing, is hard to debug, and a bug can take the keyboard down with it. Far too heavy for the benefit. |
| WinUSB replacement for the keyboard interface | Read the keyboard's USB reports directly in user space, which would expose the real Fn flag | Re-implements the whole keyboard, including key repeat. The keyboard would be dead at the login screen, and a crash leaves no working Apple keyboard. See [FINDINGS](FINDINGS.md) for why the real Fn flag is out of reach otherwise. |

## Decision

Promote a spare key that Windows *can* see (F19) to act as Fn, and translate the combinations in a small
user-mode program:

- A **low-level keyboard hook** watches for F19 and the keys pressed with it.
- **`SendInput`** emits the standard volume and media key codes. Windows treats them like any media key.
- **Brightness** is set directly through the interfaces Windows itself uses: **WMI** for a laptop panel,
  and the **Monitor Configuration API (DDC/CI)** for external monitors.

Why F19 specifically: full-size Apple keyboards have F13-F19, most laptop keyboards do not, so the
Fn key can never be triggered by the laptop keyboard. That sidesteps the usual trap of swapping Option
and Command on one keyboard and thereby breaking the other.

## Trade-offs accepted

- **It is not the real Fn key.** It is a stand-in on a different physical key.
- **The program sees every key press** because that is what a keyboard hook does. The mitigation is
  transparency: the source is short and has no network code.
- **Brightness depends on monitor support** for DDC/CI. Some monitors, docks or cables do not pass it.
- **It does not work on the secure desktop** (login screen, UAC prompts), as is normal for user-mode hooks.
- **No on-screen indicator for brightness yet.** Windows shows its own volume flyout, but there is no
  equivalent for brightness. See the [roadmap](ROADMAP.md).
