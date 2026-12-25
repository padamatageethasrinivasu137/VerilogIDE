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

These guides describe the implementation audited at commit
[`0904308`](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/0904308dedeb7b309910977688af8f1e4e315ef8).
The existing six fixture checks passed on [Linux CI](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51788103183/job/160103080768)
at that revision. This establishes Icarus fixture compilation/run and VCD
generation where applicable, not a full IDE UI or functional assertion suite.

Native keyboard, accessibility, window resizing, fresh-install and recovery
acceptance remain in the [acceptance ledger](../checklist.md). Screenshots
will be refreshed from the accepted release candidate. The existing workspace
image is an earlier native CI capture, not a current release screenshot.

For feedback see [Try it](TRY_IT.md), [Contributing](../CONTRIBUTING.md)
and [Security](../SECURITY.md). For the release status see
[development notes](RELEASE_NOTES.md) and [release preparation](RELEASE.md).
