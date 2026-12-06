# Roadmap

Ideas and plans, not promises. The project is small on purpose; anything that adds a driver, a service, a
dependency or administrator rights is out of scope (see [RATIONALE](RATIONALE.md)).

## v0.1.0 - done

- [x] F19 Fn layer: volume, media, mute
- [x] Brightness for external monitors (DDC/CI) and the laptop panel (WMI, with Shift)
- [x] Tap F19 for Context Menu
- [x] Diagnostic tools, build script, CI

## Next iteration (v0.2) - make it comfortable to live with

- [ ] **Measure and publish the footprint** (memory, idle CPU, startup impact), so the "light" claim has
      numbers behind it, ideally compared with the alternatives in the rationale.
- [ ] **Settings file** next to the exe for the Fn key, key map, brightness step and tap time, so changes
      do not need a rebuild.
- [ ] **Start with Windows** toggle in the tray menu.
- [ ] **Brightness on-screen indicator**, so brightness feels like volume does.
- [ ] Choose the brightness target per combination, not only Shift for laptop (for example, "all displays").
- [ ] Release build attached to GitHub Releases, with checksums.

## Later (v0.3 and beyond)

- [ ] Optionally handle the other spare-key remaps people keep in a separate tool (for example F13-F18 as
      volume or screenshot keys), so no second remapper is needed alongside this one.
- [ ] Per-key actions beyond key presses (run a program, open a URL).
- [ ] Investigate why a second external monitor ignores DDC/CI, and surface a clear message in the tray
      when a display cannot be controlled.
- [ ] Try the Eject key (it lives on the keyboard's separate Consumer Control interface) as an alternative Fn.
- [ ] Verify on Windows 11 and other Apple keyboard models; document differences.
- [ ] Unit-testable core: separate the Fn state machine from the hook so it can be tested without Windows.

## Won't do

- Kernel drivers, filter drivers or services.
- Reading the real Apple Fn flag. See [FINDINGS](FINDINGS.md) and [RATIONALE](RATIONALE.md) for why that
  needs a driver or taking over the keyboard.
- Anything that records typed text.
