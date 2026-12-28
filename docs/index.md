# VerilogIDE documentation

VerilogIDE is a free, MIT-licensed macOS environment for writing hardware
description languages (HDL), running Icarus simulations and inspecting VCD
waveforms. It is a development build, not yet a supported stable release.

## Start here

1. [Install from source](installation.md) — requirements, tools, build and update.
2. [Run your first simulation](quick-start.md) — a working multiplexer.
3. [Learn with the included circuits](tutorials/basic-circuits.md) — a truth table,
   deterministic AND-gate stimulus and a prediction exercise.
4. [Tour the workspace](user-guide.md) — Explorer, editor, panels and terminal.

## Reference

| Guide | Contents |
| --- | --- |
| [Project and file management](project-management.md) | Create/open a project, save, import, rename, recovery and cleanup precautions |
| [Simulation](simulation.md) | Testbenches, compilation, settings, diagnostics and output |
| [Waveforms](waveform-viewer.md) | VCD, Signals panel, GTKWave and stale results |
| [Settings](settings.md) | General, Editor, Terminal, Tools and Simulation |
| [Keyboard shortcuts](keyboard-shortcuts.md) | App, editor, Explorer and terminal focus |
| [Troubleshooting](troubleshooting.md) | Installation, compilation, waveform, file and UI problems |
| [FAQ](faq.md) | Scope, supported platforms and licensing |
| [Developer guide](developer-guide.md) | Architecture, tests, reproducibility and documentation maintenance |

## Status and evidence

See the [verification matrix](../TESTING.md), [development report](../report.md)
and [acceptance ledger](../checklist.md) for the difference between tested
behavior and pending owner checks. The [trace capture](sample-trace.png)
comes from the development build on Apple Silicon.

For feedback see [Try it](TRY_IT.md), [Contributing](../CONTRIBUTING.md)
and [Security](../SECURITY.md). For the release status see
[development notes](RELEASE_NOTES.md) and [release preparation](RELEASE.md).
