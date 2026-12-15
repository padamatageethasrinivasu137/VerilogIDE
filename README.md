# VerilogIDE — Native macOS Xcode Project

VerilogIDE is a SwiftUI/AppKit macOS IDE for Verilog/SystemVerilog. The application
is a native Xcode project; its UI-independent engineering functionality is a
local Swift package.

## Requirements

- macOS 14 or later
- Xcode 15.3 or later (recommended: current stable Xcode)
- Icarus Verilog (`iverilog` and `vvp`) for simulation
- GTKWave for external waveform viewing (optional)
- FPGA workflows are excluded from the active v1 application; existing FPGA sources and user data are retained.

## Open in Xcode

1. Open `VerilogIDE.xcodeproj`.
2. Select the `VerilogIDE` scheme and `My Mac` destination.
3. Build and run with **Product > Run** (`⌘R`).
4. Select a SwiftUI view source file and choose **Editor > Canvas** / **Show Canvas**.
5. Build the core package tests separately with `Scripts/test_all.sh`.

The project references `Packages/VerilogIDECore` as a local Swift package.
Do not move that directory independently of the Xcode project.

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
The production preview embeds the same `PlainTextEditor` representable used by
`EditorPane`, so it exercises the actual editor host rather than an unused
alternative implementation.

- If the minimal probe displays text but the production preview is blank, inspect
  the `PlainTextEditor` coordinator and TextKit lifecycle.
- If both are blank, investigate AppKit/TextKit host setup and appearance.
- If both display, but the app editor is blank, inspect `EditorPane` sizing,
  selected tab identity, and application state updates.

## Build

```bash
Scripts/build_app.sh
```

## Tests

For the complete baseline gate on macOS (Xcode, Swift and Icarus installed):

```bash
Scripts/test_all.sh
```

This records tool versions, runs the Swift core tests and six sample checks in temporary copies, and builds the native Debug application. It does not launch the GUI or install the app. The sample checks do not prove the entire GUI simulation pipeline. Native editor, terminal, file operations and waveform interaction still require manual verification.

GitHub Actions also runs this baseline on pushes to main and pull requests. See [macOS verification](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions). A passing CI build does not replace manual macOS UI acceptance.

For individual checks:

```bash
swift test --package-path Packages/VerilogIDECore
Scripts/verify_samples.sh
```

The sample verification script requires both `iverilog` and `vvp` (on macOS,
install with `brew install icarus-verilog`). See `INTEGRATION_NOTES.md` for the
keyboard reference, integration details, terminal integration, and
verification status.

## Apply an update to an existing checkout

From the extracted update directory:

```bash
Scripts/install_update.sh "$HOME/desktop/projects/VerilogIDE_Native_Xcode"
```

The installer creates a timestamped backup next to the target project before
copying the updated source and project files.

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

Stop simulations and close external tools using the output first. **Clean**
checks local ownership records for up to 128 runs in this project. Review each
path in the confirmation list. Clean permanently removes approved entries.
For older outputs choose **Build → Review Legacy Simulation Files**.
This uses content recognition. It can include files produced by other tools.
Cancel if any listed file should be kept. Open files, links, custom settings
and unrecognized entries are protected.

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
