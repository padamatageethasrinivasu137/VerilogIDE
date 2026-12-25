# VerilogIDE

[![Verification](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/workflows/macos-verify.yml/badge.svg?branch=main)](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/workflows/macos-verify.yml)

Write a Verilog module, run its testbench with Icarus Verilog and inspect the
resulting waveform in a native macOS workspace. The SwiftUI and AppKit editor
supports HDL indentation, module navigation, find and replace, and a built-in
terminal. SystemVerilog simulation support depends on Icarus.

**Development build.** See [development notes](docs/RELEASE_NOTES.md) for recent changes.
VerilogIDE is free and open source. Original project code is licensed under the
[MIT License](LICENSE), Copyright (c) 2026 Padamata Geetha Srinivasu.
Third-party components retain their own terms; see [third-party notices](THIRD_PARTY_NOTICES.md).
The official project is intended to remain free; MIT also allows commercial reuse.

**New here?** Start with the [documentation home](docs/index.md), then follow the
[installation guide](docs/installation.md) and [first simulation walkthrough](docs/quick-start.md).
Learn with [two included circuits](docs/tutorials/basic-circuits.md) or consult
[troubleshooting](docs/troubleshooting.md).

![Earlier native CI capture of VerilogIDE source editor and project explorer showing the mux2 testbench on macOS](docs/sample-workspace.png)

*Earlier native CI sample capture. Updated release-candidate screenshots are pending.*

## Quick start

Use macOS 14 or later with full Xcode 15.3 or newer. Install Icarus Verilog
with Homebrew if `iverilog` and `vvp` are missing. Xcode downloads the pinned
SwiftTerm package on the first build. GTKWave is optional for external viewing.

```bash
brew install icarus-verilog
git clone https://github.com/padamatageethasrinivasu137/VerilogIDE.git
cd VerilogIDE
open VerilogIDE.xcodeproj
```

Choose the **VerilogIDE** scheme and **My Mac** destination, then press ⌘R
in Xcode. To create a local unsigned build instead, use
`Scripts/build_app.sh`. Its output is `build/VerilogIDE.app`.

## First simulation

1. In VerilogIDE press **⇧⌘O** and select the [mux2_demo](Samples/mux2_demo) folder.
2. Open [mux2_tb.v](Samples/mux2_demo/testbench/mux2_tb.v) in the explorer.
   Press **⌘R**. If prompted, select `mux2_tb`.
3. Check the Simulation panel for changes to `a`, `sel` and `y`. The design
   selects `a[0]` when `sel` is zero and `a[1]` when it is one.
4. Inspect Signals or press **⇧⌘W** with GTKWave installed. For a first run
   in a clean checkout, look for `simulation/waveform.vcd`.

Only run trusted projects. The simulator and terminal use your account's
permissions. Read the [security notes](SECURITY.md) before running outside code.

## Editing HDL

The source editor disables macOS smart quotes, automatic dash conversion,
text replacements and spelling corrections. Type straight quotes in HDL
literals and strings. Existing files and pasted Unicode stay intact. Retype
any curly quotes that already broke a literal.

```verilog
module quote_check;
    reg [7:0] a;
    reg sel;
    initial begin
        a = 8'hFF;
        sel = 1'b0;
        $display("a=%h sel=%b", a, sel);
    end
endmodule
```

| Action | Shortcut |
| --- | --- |
| Show completions | Control-Space |
| Go to module definition | F12 or ⌥⌘G |
| New terminal | ⌘T |
| Stop simulation | ⌘. |
| Show or hide the bottom panel | ⌘J |

## Help improve VerilogIDE

Try the [student testing guide](docs/TRY_IT.md), [report a bug](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=bug.yml)
or [suggest a feature](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=feature.yml).
See [contributing](CONTRIBUTING.md) for focused checks and [release preparation](docs/RELEASE.md)
for the remaining review steps. FPGA workflows are outside the current scope.

## Documentation

| For users | For contributors |
| --- | --- |
| [Workspace and editor](docs/user-guide.md) | [Developer guide](docs/developer-guide.md) |
| [Project management](docs/project-management.md) | [Contribution guide](CONTRIBUTING.md) |
| [Simulation](docs/simulation.md) and [waveforms](docs/waveform-viewer.md) | [Release checklist](docs/RELEASE.md) |
| [Settings](docs/settings.md) and [keyboard shortcuts](docs/keyboard-shortcuts.md) | [Security](SECURITY.md) |
| [Troubleshooting](docs/troubleshooting.md) and [FAQ](docs/faq.md) | [Third-party notices](THIRD_PARTY_NOTICES.md) |

## Project layout

- `VerilogIDE/App`: app entry point and root content view
- `VerilogIDE/State`: application state and run workflows
- `VerilogIDE/Models`: app-facing UI models
- `VerilogIDE/Editor`: AppKit/TextKit editor and rendering diagnostics
- `VerilogIDE/Terminal`: integrated terminal UI/session integration
- `VerilogIDE/Views`: workspace and sheet views
- `VerilogIDE/PreviewSupport`: preview guidance and fixtures
- `Packages/VerilogIDECore`: UI-independent engine and unit tests
- `Samples`: Verilog sample projects
- `Scripts`: build and verification scripts

## Editor rendering investigation

Open `VerilogIDE/Editor/EditorRenderingLab.swift` in Xcode and show Canvas.
Compare **AppKit TextKit — Minimal Probe** with **Production EditorPane Text View**.
The production preview embeds the same `CodeEditor` representable used by
`EditorPane`, so it exercises the actual editor host rather than an unused
alternative implementation.

- If the minimal probe displays text but the production preview is blank, inspect
  the `PlainTextEditor` coordinator and TextKit lifecycle.
- If both are blank, investigate AppKit/TextKit host setup and appearance.
- If both display, but the app editor is blank, inspect `EditorPane` sizing,
  selected tab identity, and application state updates.

## Tests

For the complete baseline gate on macOS (Xcode, Swift and Icarus installed):

```bash
Scripts/test_all.sh
```

This runs core tests and six isolated Icarus checks, builds Debug, then
opens a temporary window to test quote entry in the production editor.
The full workspace and interactive terminal checks are separate. See
[the test matrix](CONTRIBUTING.md#before-proposing-a-change).

[GitHub Actions](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions)
also runs the samples on Linux independently of macOS availability. The Mac
job checks the native editor, captures the sample workspace and builds Release.
If the Intel pool is unavailable, use **Run workflow** and choose `macos-26`.
To capture the same sample locally, run `CAPTURE_SAMPLE=1 Scripts/test_all.sh`
and inspect `build/sample-workspace.png`.

For individual checks:

```bash
swift test --package-path Packages/VerilogIDECore
Scripts/verify_samples.sh
```

The sample verification script requires both `iverilog` and `vvp` (on macOS,
install with `brew install icarus-verilog`). See `INTEGRATION_NOTES.md` for the
keyboard reference, integration details, terminal integration, and
verification status.

## Updating a Git checkout

Check `git status --short --branch`. Save local changes before updating. On a
clean main branch run `git pull --ff-only origin main` and rebuild in Xcode.
Keep personal projects outside this checkout. See [release preparation](docs/RELEASE.md)
for update and recovery checks.

The application is intentionally not App Sandbox restricted because it launches
external toolchains and a user-selected shell. Review signing and distribution
settings before distributing outside local development.

### Native terminal dependency

The terminal uses [SwiftTerm v1.10.1](https://github.com/migueldeicaza/SwiftTerm/tree/5c83a9d214e7354697624c11deb4e488bdcfabad), pinned by commit in the Xcode project. Xcode resolves the package on the first build (network required once; cache reused afterwards). Its MIT license is bundled in the application. The IDE owns PTY launch, ordered I/O and close lifecycle; the native regression exercises full-screen programs and interactive input. See [the regression instructions](INTEGRATION_NOTES.md#native-verification). Remote escape sequences are not permitted to write the host clipboard; user-initiated copy/paste remains available.

### Running a simulation

Open a source or testbench and check the project path in Settings →
Simulation. Choose **Save for Project** to store local overrides or **Use
Defaults** to remove them. With no project open, use **Save Defaults**.
Leave Top module and Ordered sources blank for automatic detection. To override
the order, list the files in compiler order, including the testbench.
Quote paths with spaces, for example `"rtl files/adder.sv" tb/adder_tb.sv`.
Use `DEBUG WIDTH=8` for defines. These fields do no shell expansion.

Run trusted code only. Use a single literal relative `$dumpfile` path without
`..`. The runtime starts in a fresh sibling of the output folder. With the
default layout, `../programs/data.hex` still works. Files stored directly
in `simulation/` are absent from that fresh directory. Check the Simulation
log for extra files retained under the run's build directory.

The IDE validates a new waveform before publishing it. If the target already
exists and ownership cannot be verified, look for `wave-<run>.vcd` in the
same folder. **Previous** marks results from an earlier run. If GTKWave
doesn't confirm a refresh, use **Reload Waveform** in GTKWave.

### Reviewing Clean

Stop simulations and close external tools using the output first. The **Clean**
toolbar menu, Build menu and command palette provide four choices:

- **Clean Build**: verified compiler executables and generated wrappers; safely
  remove empty build containers.
- **Clean Waveforms**: verified VCD files only.
- **Clean All Generated Files**: the combined verified build and waveform scope.
- **Advanced Cleanup**: individually select recognizable legacy Icarus outputs
  and thin Mach-O/ELF binaries directly in `scripts/output` or `output`.
  Recognition is not proof of ownership; all choices start unchecked.

Every final preview shows paths, reasons and logical sizes. Cancel is the
default. Confirmation permanently removes only reviewed, still-matching items.
Normal modes check local ownership records for up to 128 runs. Open documents,
source folders, custom scripts, GTKWave settings, recovery files, links,
unknown files and external bundles such as `.dSYM` are protected. Nonempty
directories are never removed recursively. Close external tools first.

To bound compiler output, enable **Keep only the latest 10 verified compiler
builds** in Settings → Simulation and save for this project. It starts off.
After a successful run the IDE removes unchanged older compiler binaries,
generated wrappers and their empty run folders. It keeps waveforms, history,
unknown files and additional testbench output.

### Integrated terminal

Use ⌘T for a new tab and the two split buttons to arrange up to four panes
side by side or above one another. The latest split direction applies to
the whole tab. Drag the dividers to resize. Settings → Terminal changes the
font and size. With a terminal focused, ⌘F searches a read-only snapshot of
its scrollback. Reopen Find to include newer output. ⌘K clears the selected
pane outside full-screen programs. ⌘W closes the focused pane.
