# VerilogIDE documentation

VerilogIDE is a free, MIT-licensed macOS environment for writing hardware
description languages (HDL), running Icarus simulations and inspecting VCD
waveforms. Version 1.1 builds from source. See the [installation guide](installation.md) for requirements.

## Start here

1. [Install from source](installation.md) — requirements, tools, build and update.
2. [Create your first project](first-project.md) — an AND gate, a passing test and two mistakes to debug.
3. [Open an existing project](quick-start.md) — a working multiplexer.
4. [Run the clocked counter](../Samples/Exercises/README.md) — compare the IDE with Icarus in Terminal.
5. [Learn with the included circuits](tutorials/basic-circuits.md) — an AND gate,
   a multiplexer and five self-checking SystemVerilog projects.
6. [Tour the workspace](user-guide.md) — Explorer, editor, panels and terminal.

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
