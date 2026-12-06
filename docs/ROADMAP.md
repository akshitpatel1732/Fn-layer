# Roadmap

Ideas and plans, not promises. The project is small on purpose; anything that adds a driver, a service, a
dependency or administrator rights is out of scope (see [RATIONALE](RATIONALE.md)).

## v0.1.0 - done

- [x] F19 Fn layer: volume, media, mute
- [x] Brightness for external monitors (DDC/CI) and the laptop panel (WMI, with Shift)
- [x] Tap F19 for Context Menu
- [x] Diagnostic tools, build script, CI

## Next iteration (v0.2) - make it comfortable to live with

Shape of the app: **one exe that installs itself.** On first run it asks once, copies itself to
`%LOCALAPPDATA%\Programs\Fn Layer`, adds a Start Menu shortcut (so Windows search finds it) and an entry in
Apps & features (so it uninstalls normally). No admin rights, no separate installer, no wizard. Settings live
in `%APPDATA%\FnLayer`, so there is no folder to create or keep next to the exe.

- [ ] **Footprint baseline** of v0.1.0 on the original laptop, then a written budget
      (see [FOOTPRINT](FOOTPRINT.md)). `--bench` and `tools/Measure-Footprint.ps1` are in place.
- [ ] **Self-install and uninstall** as above, with an uninstall that keeps settings unless asked.
- [ ] **Settings file** in `%APPDATA%\FnLayer`: plain text, saved atomically with a backup, defaults
      regenerated if missing or damaged, with Export and Import in the settings window.
- [ ] **Settings window**, created when opened and released when closed. The tray menu stays short
      (Enabled, Settings, Exit) and a double-click opens settings. Starting the app again while it is
      running opens settings; starting it with Windows goes straight to the tray.
- [ ] **Start with Windows** toggle (per user, no admin).
- [ ] **Choose the Fn key** by pressing it, instead of editing anything.
- [ ] **F3 as Task View** (Win+Tab) and **F4 as Task Manager** (Ctrl+Shift+Esc), matching the icons on
      the Apple keyboard.
- [ ] Release build attached to GitHub Releases, with checksums and the footprint numbers for that release.

## Later (v0.3 and beyond)

- [ ] **Per-display brightness:** hold Fn and a display number (1, 2, 3) while pressing the brightness keys,
      with plain Fn + brightness acting on the primary display. This needs Windows' own "Identify" numbers,
      which are not the same as the `\\.\DISPLAY` names, so a probe comes first to find out how Windows
      numbers them (`tools/DisplayProbe.ps1` collects the candidates). Fallbacks: left-to-right position, or
      numbers the user assigns in settings.
- [ ] **Eject as an alternative Fn.** Confirmed to reach Windows (as a raw HID report on the keyboard's
      consumer-control interface), so it needs a second input path via Raw Input.
- [ ] Brightness on-screen indicator, so brightness feels like volume does.
- [ ] Say so in the tray when a display cannot be controlled (some monitors only answer DDC/CI once it is
      switched on in their own menu).
- [ ] Optionally handle the other spare-key remaps people keep in a separate tool (for example F13-F18 as
      volume or screenshot keys), so no second remapper is needed alongside this one.
- [ ] Per-key actions beyond key presses (run a program, open a URL).
- [ ] Verify on Windows 11 and other Apple keyboard models; document differences.
- [ ] Unit-testable core: separate the Fn state machine from the hook so it can be tested without Windows.
- [ ] A better icon and a better name (avoiding Apple and Mac trademarks), decided before the project is
      linked from anywhere permanent.

## Won't do

- Kernel drivers, filter drivers or services.
- Reading the real Apple Fn flag. See [FINDINGS](FINDINGS.md) and [RATIONALE](RATIONALE.md) for why that
  needs a driver or taking over the keyboard.
- Anything that records typed text.
