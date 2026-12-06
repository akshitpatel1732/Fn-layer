# Contributing

Thanks for taking an interest. This is a small project with a deliberately narrow scope, so please read
[docs/RATIONALE.md](docs/RATIONALE.md) first.

## Ground rules

- **No drivers, services or administrator requirements.**
- **No third-party runtime dependencies.** Only what ships with Windows and .NET Framework 4.x.
- **C# 5 only.** The build uses the compiler that ships with Windows, which does not understand newer
  syntax. No string interpolation (`$"..."`), `?.`, `nameof`, expression-bodied members or `out var`.
- **Keep the hook fast.** Nothing slow (WMI, DDC/CI, file or network access) may run inside the keyboard
  hook callback; hand it to the worker thread.
- **Never record typed text.** Logging may describe actions the program takes, not keys the user types.
- Keep the source readable. Auditability is a feature.

## Building

```powershell
powershell -ExecutionPolicy Bypass -File build\Build-FnLayer.ps1
```

The same build runs in GitHub Actions on every push and pull request, along with a check that the
PowerShell scripts parse.

## Testing

There is no automated test suite yet; behaviour depends on real keyboards and monitors. Before opening a
pull request, run the program with `--log` and check each of these by hand:

- [ ] Hold F19 + F11 / F12: volume down / up, repeating while held
- [ ] Hold F19 + F10: mute toggles once per press
- [ ] Hold F19 + F7 / F8 / F9: previous / play-pause / next, once per press
- [ ] Hold F19 + F1 / F2: external monitor brightness changes (if the monitor supports DDC/CI)
- [ ] Hold Shift + F19 + F1 / F2: laptop panel brightness changes (if you have one)
- [ ] Tap F19 alone: Context Menu key; tapping then holding does not send it twice
- [ ] Hold F19 + an unmapped key: the key types normally and F19 does not send a context menu on release
- [ ] The tray **Enabled** toggle and **Exit** work, and Exit leaves keys behaving normally
- [ ] Starting a second copy does nothing

Please note the Windows version, keyboard and monitor you tested with in the pull request.

## Reporting bugs

Use the checklist in [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md#reporting-a-problem). Output from the
tools in `tools/` is the most useful thing you can attach.

## Commit style

Short imperative subject line ("Add start-with-Windows toggle"), a body when the reason is not obvious.
Update [CHANGELOG.md](CHANGELOG.md) under **Unreleased** for anything user-visible.

Authorship is recorded honestly: commits written by Claude are authored as Claude and end with a
`Co-Authored-By` trailer naming the model; commits written by a human contributor are authored by that person.
See [How this project is made](README.md#how-this-project-is-made).
