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
Learn with [the included circuits and self-checking RTL exercises](docs/tutorials/basic-circuits.md) or consult
[troubleshooting](docs/troubleshooting.md).

![Native mux2 simulation with selected traces and time cursor](docs/sample-trace.png)

*The native [trace viewer](docs/waveform-viewer.md) shows the mux2 testbench in a disposable project. GTKWave is optional.*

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
in Xcode. To create a local ad-hoc signed Release build instead, use
`Scripts/build_app.sh`. Its output is `build/VerilogIDE.app`.

## First simulation

1. Make a [working copy](docs/quick-start.md) of [mux2_demo](Samples/mux2_demo) from the checkout. In VerilogIDE press **⇧⌘O** and select the copy.
2. Open [mux2_tb.v](Samples/mux2_demo/testbench/mux2_tb.v) in the explorer.
   Press **⌘R**. If prompted, select `mux2_tb`.
3. Check the Simulation panel for changes to `a`, `sel` and `y`. The design
   selects `a[0]` when `sel` is zero and `a[1]` when it is one.
4. Choose **Signals → Trace** or press **⇧⌘W** with GTKWave installed. For a first run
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
| Go to line | ⌥⌘L |
| Find in Files | ⇧⌘F |
| Show or hide Explorer | ⌘B |
| Open command palette | ⇧⌘P |
| New terminal | ⌘T |
| Stop simulation | ⌘. |
| Show or hide the bottom panel | ⌘J |

## Help improve VerilogIDE

Try the [student testing guide](docs/TRY_IT.md), [report a bug](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=bug.yml)
or [suggest a feature](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=feature.yml).
See [contributing](CONTRIBUTING.md) for focused checks and [release preparation](docs/RELEASE.md)
for the remaining review steps. FPGA workflows are outside the current scope.

## Documentation

[Changes](CHANGELOG.md) · [Progress](PROGRESS.md) · [Verification](TESTING.md)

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
  the `CodeEditor` coordinator and TextKit lifecycle.
- If both are blank, investigate AppKit/TextKit host setup and appearance.
- If both display, but the app editor is blank, inspect `EditorPane` sizing,
  selected tab identity, and application state updates.

## Tests

For the complete baseline gate on macOS (Xcode, Swift and Icarus installed):

```bash
Scripts/test_all.sh
```

This runs core tests and eleven isolated Icarus checks, builds Debug, then
tests editor input, file safety, project switching and simulations in a temporary native app. See [testing](TESTING.md).
The full workspace and interactive terminal checks are separate. See
[the test matrix](CONTRIBUTING.md#before-proposing-a-change).

[GitHub Actions](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions)
also runs the samples on Linux independently of macOS availability. The Mac
job checks the native editor, captures the sample workspace and builds Release.
The workflow defaults to Apple Silicon (`macos-26`). To check Intel, use
**Run workflow** and choose `macos-26-intel`.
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
Defaults** to remove them. Choose **Defaults for all projects** to edit shared values.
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
shows an old trace, close that viewer and open the new VCD from Signals.
Use the native Trace view to inspect reruns without restarting GTKWave.

### Reviewing Clean

Stop simulations and close external tools using the output first. **Clean**
checks local ownership records for up to 128 runs in this project. Review each
path in the confirmation list. Clean permanently removes approved entries.
For older outputs choose **Build → Review Legacy Simulation Files**.
This uses content recognition. It can include files produced by other tools.
Cancel if any listed file should be kept. Open files, links, custom settings
and unrecognized entries are protected.

To bound compiler output, enable **Prune older verified compiler builds after success**
in Settings → Simulation → Runtime. Choose 1–100 builds and save for this project. It starts off.
After a successful run the IDE removes unchanged older compiler binaries,
generated wrappers and their empty run folders. It keeps waveforms, history,
unknown files and additional testbench output.

### Integrated terminal

Use ⌘T for a new tab and the two split buttons to arrange up to four panes
side by side or above one another. The latest split direction applies to
the whole tab. Drag the dividers to resize. Settings → Terminal changes the
font, size and bell. Shell and scrollback settings apply to new panes. With a terminal focused, ⌘F searches a read-only snapshot of
its scrollback. Reopen Find to include newer output. ⌘K clears the selected
pane outside full-screen programs. ⌘W closes the focused pane.
