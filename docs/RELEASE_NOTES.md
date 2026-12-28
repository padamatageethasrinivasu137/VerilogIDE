# VerilogIDE development notes

These changes are on main. A stable version has yet to be published.

## Version 1.1 · source build

- [Build the app](installation.md), [create an AND gate](first-project.md) or [simulate a counter](../Samples/Exercises/README.md).
- Open Verilog and SystemVerilog sources and headers from macOS. VCD files open for viewing.
- Keep deferred workspace tabs when quitting with recovery pending and no workspace document open.

- Inspect VCD values and zoom in Signals → Trace. A stale GTKWave window
  must be closed before opening the updated file in a fresh viewer.
- Configure compilation, runtime and display separately. Project overrides
  stay local. New editor, workspace and terminal controls are listed in
  [Settings](settings.md).
- Check runtime failures even on a zero simulator exit. Run the
  [five RTL exercises](tutorials/basic-circuits.md) to explore the workflow.
- Recovery, conflict checks, safe moves and reviewed cleanup protect edits
  and unowned files. Review [project management](project-management.md).

## Typing HDL on macOS

- The source editor turns off smart quote replacement. Double quotes in
  `$dumpfile("wave.vcd")` and the apostrophe in `4'hD` should stay straight
  even when the system preference is enabled.
- The editor also turns off automatic dashes, text replacements, spelling
  corrections and smart insertion spacing. Terminal input is unchanged.
- There is no file migration. Retype the affected punctuation in existing
  HDL literals. Preserve intentional Unicode in comments and strings.

## Testing and onboarding

- A native input check mounts the production editor, exercises both quote
  keys and verifies the bound document. The eleven sample checks also run
  independently on Linux.
- The [quick start](../README.md#quick-start) and [mux exercise](TRY_IT.md)
  walk through a simulation using only files in the repository.
- For a local update, check the [Git instructions](../README.md#updating-a-git-checkout).
  Local build scripts do not install into Applications or provide a signed,
  notarized distribution.

## Documentation

A structured [documentation home](index.md) now links the installation and
beginner walkthrough, project/editor, simulation, waveforms, settings,
troubleshooting, tutorials and developer guides. They describe the development
build, not a stable release. Release-candidate screenshots and a physical
Mac beginner walkthrough remain pending.

## Before release

See the [release checklist](RELEASE.md) and [acceptance ledger](../checklist.md).
Original project code is now [MIT-licensed](../LICENSE) and the official project
is intended to remain free. See [third-party notices](../THIRD_PARTY_NOTICES.md).
Owner review, binary distribution checks and stable release approval remain pending.
