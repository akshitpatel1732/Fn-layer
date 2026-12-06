# Troubleshooting

First step for any problem: start the program with logging and look at what it records.

```powershell
bin\FnLayer.exe --log
```

The log is written to `%TEMP%\FnLayer.log`. It contains only actions the program took, never typed text.

## Nothing happens when I hold F19

- **Another tool is remapping F19 first.** Low-level keyboard hooks are called most-recently-installed
  first. If PowerToys Keyboard Manager (or similar) maps F19, it can change the key before this program
  sees it. Remove the F19 mapping there, or exit that tool, then restart Fn Layer.
- **The program is not running or is disabled.** Check the tray icon; the **Enabled** item should be ticked.
- **Your Fn key is not F19.** The key is the `FnVk` constant at the top of `src/FnLayer.cs`. Change it and
  rebuild if you want a different key.
- Run `tools/FnLogger.ps1` and press the key. If Windows does not report an `F19` event, the keyboard
  is not sending it.

## Brightness does not change on my external monitor

- Check the monitor's on-screen menu for a **DDC/CI** setting and make sure it is on.
- Connect directly to the monitor if you use a dock or adapter; some do not pass DDC/CI.
- Run `tools/BrightnessProbe.ps1`. If your monitor shows "DDC/CI: not supported or not responding", the
  program cannot control it.
- Plug or unplug a display, or change the display configuration, and try again. The program re-checks
  displays after such changes.
- `--log` shows lines such as `DDC/CI brightness monitors: ...`. "(none)" means no display answered.

## Brightness does not change on the laptop panel

- You must hold **Shift** as well as Fn: Shift+Fn+F1/F2 control the laptop panel, and plain Fn+F1/F2
  control external monitors.
- Desktop PCs have no internal panel, so there is nothing to control.
- Run `tools/BrightnessProbe.ps1`; the WMI section should list a current level.

## Windows Defender or SmartScreen blocks the exe

The exe is unsigned and installs a keyboard hook, both of which security software treats with suspicion.
Build it yourself from the source (see the README) rather than downloading a binary, and read
`src/FnLayer.cs` if you want to confirm what it does.

## Volume or media keys control the wrong thing

Fn Layer sends the standard Windows media key codes, so whichever program Windows treats as the active
media target receives them, exactly as it would from a media keyboard.

## A key stays "stuck" or Fn seems held

Close the program from the tray icon, or end `FnLayer.exe` in Task Manager. The hook is removed
immediately and keys return to normal. If it happens repeatedly, send the `--log` output.

## Reporting a problem

Include: Windows version, the Apple keyboard model and USB ID (the `VID_xxxx&PID_xxxx` in `FnLogger.ps1`
output), the monitor model, the output of `tools/BrightnessProbe.ps1`, and the `--log` output.
