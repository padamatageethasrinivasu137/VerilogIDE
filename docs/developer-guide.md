# Developer guide

[Documentation home](index.md) · [Contributing](../CONTRIBUTING.md)

## Architecture

| Area | Responsibility |
| --- | --- |
| [App](../VerilogIDE/App) | SwiftUI application entry, menus, toolbar and workspace sizing |
| [State](../VerilogIDE/State) | AppState coordinates editor tabs, directory snapshots, file operations, recovery and run workflows |
| [Editor](../VerilogIDE/Editor) | AppKit text view host, syntax/lexical editing and rendering diagnostics |
| [Models](../VerilogIDE/Models) | UI-facing models and find/replace |
| [Views](../VerilogIDE/Views) | Workspace panels and sheets/settings |
| [Terminal](../VerilogIDE/Terminal) | SwiftTerm view integration and PTY session lifecycle |
| [VerilogIDECore](../Packages/VerilogIDECore) | Local Swift package: indexing, project safety, simulation, artifacts, process execution, diagnostics, VCD declarations and trace data |
| [Samples](../Samples) | Positive and negative HDL fixtures |
| [Scripts](../Scripts) | Build and regression entry points |

A simulation goes from a menu/toolbar command to AppState.runSimulation:
save (if enabled), find the project, snapshot preferences, build a source
index and select a testbench. The core simulation service resolves tools,
invokes Icarus and VVP, validates and publishes output with artifact identity
checks. AppState publishes diagnostics, logs and VCD state to the panels.
The VCD reader bounds native preview data and supplies the Signals panel.
GTKWave is an external process. A live viewer can hold an older file after
publication replaces that path. Reuse it with a warning and never send an
in-process reload request. Test with [the verification matrix](../TESTING.md).

The IDE owns terminal PTY handling while
SwiftTerm provides rendering/emulation. FPGA implementation is retained in
source, but outside the current user-visible release scope.

## Build and test

Use a clean checkout on macOS with full Xcode and Icarus. Read
[installation](installation.md); do not put personal projects in the source
tree. From the repository root:

| Check | Command |
| --- | --- |
| Core unit tests | `swift test --package-path Packages/VerilogIDECore` |
| Eleven independent sample checks | `Scripts/verify_samples.sh` |
| Core, samples, native Debug, editor-only probe | `Scripts/test_all.sh` |
| Full native terminal/workspace regression after Debug | `Scripts/verify_terminal.sh` |
| Include external GTKWave check, logged-in desktop | `VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh` |
| Ad-hoc signed Release and license bundle checks | `Scripts/build_app.sh` |
| Capture sample workspace in native probe | `CAPTURE_SAMPLE=1 Scripts/test_all.sh` |

The full terminal probe needs a macOS desktop and its listed shell utilities
(see [integration notes](../INTEGRATION_NOTES.md#native-verification)).
Do not confuse editor-only CI with full terminal/GTKWave checks. Linux can
run the independent Icarus fixture script; macOS UI code requires Xcode.
See [GitHub Actions](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions)
and [report](../report.md) for results at precise revisions.

## Changes and releases

Read [plan](../plan.md), [checklist](../checklist.md), [problems](../problems.md)
and [report](../report.md). Follow contributor instructions, keep changes
bounded, add regression evidence and preserve prior acceptance criteria.
Review dependencies and [third-party notices](../THIRD_PARTY_NOTICES.md)
before adding code or assets. Do not commit private RTL, generated waveforms,
build products or credentials.

Update documentation alongside any user-visible change: find the affected
guide in [index](index.md), cross-check labels and shortcuts against source,
use runnable fixtures, verify relative paths and anchors, and record the
exact source/CI revision. Never use an older image to claim new UI acceptance.
Use native screenshots from disposable projects only; label revision,
platform and scope. Refresh the workspace, toolchain, settings, simulation,
signals and GTKWave images after UI acceptance. Review
[release preparation](RELEASE.md) before tagging; release requires owner
approval and complete release gates.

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
