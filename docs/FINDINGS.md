# Findings

This is the evidence behind the design: what was measured, what it shows, and what is still inferred.
Everything here can be reproduced with the tools in [`tools/`](../tools/).

**Test setup:** Windows 10 22H2 (build 19045); wired Apple keyboard, USB ID `05AC:0220`; a laptop with
its built-in keyboard and an internal panel; a Dell C2422HE on DisplayPort; a second external monitor.
Hardware instance IDs are removed from the excerpts below.

## 1. What Windows receives from the Apple keyboard

Run with `tools/FnLogger.ps1`. The keyboard shows up as two USB interfaces:

| Interface | Windows sees it as | Notes |
|-----------|--------------------|-------|
| `MI_00` | Keyboard | Windows provides **no parsed descriptor** for it, so its contents cannot be inspected. |
| `MI_01` | HID, Consumer Control | Declares play/pause, next, previous, eject, mute, volume down, volume up. |

Key presses, each repeated several times, with and without Fn held:

| Pressed | Windows received |
|---------|------------------|
| F12 | `F12` (vk 0x7B, scan 0x58) |
| Fn + F12 | `F12`, identical to the line above |
| F11, F1 | the same `F11` and `F1`, with or without Fn |
| F7, F8, F9 | plain `F7`, `F8`, `F9` |
| F13 to F19 | plain `F13` to `F19` (scan 0x64 to 0x6A) |
| Fn alone | nothing at all |

**Conclusions**

- The Fn key is invisible to Windows, and the F-keys always arrive as plain F-keys. Nothing is translated
  in the keyboard's firmware.
- The Consumer Control interface produced no events at all. That suggests the media behaviour on a Mac is
  produced by the host driver rather than the keyboard, as in Linux's `hid-apple` driver, which translates
  F-keys using an Fn-mode table.
- F13-F19 arrive as ordinary keys, which is what makes F19 usable as a stand-in Fn.

**Still inferred.** Other sources report that Apple keyboards carry Fn as a vendor-defined HID usage
(page 0xFF, usage 0x03) inside the keyboard report
([example](https://forum.uhk.io/t/apple-language-key/2274)). We could not observe that directly because of
the missing descriptor; our evidence is behavioural, as in the table above. That is consistent with
Apple's own Windows support shipping a keyboard filter driver.

## 2. What Windows receives from the laptop keyboard

The laptop's built-in keyboard appears as a PS/2-style ACPI keyboard.

| Pressed | Windows received |
|---------|------------------|
| Fn + Up | `VolumeUp` (vk 0xAF, scan 0x30, extended) |
| Fn + Down | `VolumeDown` (vk 0xAE, scan 0x2E, extended) |
| Fn + the mute combo | `VolumeMute` (vk 0xAD, scan 0x20, extended) |
| Fn + the brightness combos | no event appeared in the log |
| F1-F12 | plain F-keys |

**Conclusions**

- The laptop's firmware consumes Fn and sends the *result*: volume keys arrive as normal media keys.
  So volume and media can be matched exactly by sending the same key codes.
- No brightness key event appeared, which is consistent with the firmware handling brightness below the
  OS. Windows has no brightness key code anyway, so there is no signal to copy and brightness has to be
  set through the display interfaces instead.

## 3. Hook timing

Each keystroke produced two records, an application-level hook event and a raw-input event that
identifies the device, with the hook event arriving first:

```
[  7107 ms]   APP-SEES   vk=0x7B (F12) ... DOWN
[  7111 ms] RAW-KEYBOARD #4  vk=0x7B (F12) ... DOWN
```

The 4-7 ms gap is why the program does not try to filter by keyboard in the hook: the device is not yet
known. See [HOW-IT-WORKS](HOW-IT-WORKS.md#design-decisions).

## 4. Brightness control

Run with `tools/BrightnessProbe.ps1 -Test`:

| Display | Interface | Result |
|---------|-----------|--------|
| Laptop internal panel | WMI | Works. 101 levels (0-100); a +10 change and restore were accepted. |
| Dell C2422HE (DisplayPort) | DDC/CI | Works. Range 0-100; a +10 change and restore were accepted. |
| Second external monitor | DDC/CI | Did not respond to DDC/CI. |
| Laptop panel, via DDC/CI | DDC/CI | Not supported, as expected for an internal panel. |

**Caveats.** DDC/CI support varies by monitor. It may need enabling in the monitor's on-screen menu, and
docks or adapters can block it. Microsoft [warns that many monitors only partly implement the
standard](https://learn.microsoft.com/windows/win32/api/highlevelmonitorconfigurationapi/nf-highlevelmonitorconfigurationapi-getmonitorcapabilities).
The second monitor's failure has not been investigated.

## 5. End-to-end result

With Fn Layer v0.1.0 running, every mapped combination worked on the test setup, including repeated runs
and Shift+brightness for the laptop panel. This was manual testing by the author, not an automated suite.

## Reproducing

```powershell
powershell -ExecutionPolicy Bypass -File tools\FnLogger.ps1          # keyboards; Esc x3 to stop
powershell -ExecutionPolicy Bypass -File tools\BrightnessProbe.ps1   # add -Test to nudge brightness
```

Please include the output when reporting that another keyboard or monitor behaves differently.
