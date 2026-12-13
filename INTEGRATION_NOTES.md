# VerilogIDE integration pass

## Scope

This update focuses on editor/sidebar behavior, terminal interaction, simulation,
cleanup, and source-project hygiene. The FPGA/Vivado workflows are intentionally
left as they were; this pass does not claim to validate FPGA synthesis or board
programming.

## Integration changes

- Sidebar expansion state is owned by `AppState`, so refreshes and file operations
  do not discard the expanded folder state unnecessarily.
- Rename/move path remapping updates open tabs, selection, expanded folders,
  diagnostics, search hits, and pending editor navigation before rebuilding the
  workspace snapshot. A successful rename selects the destination URL.
- Selecting a file no longer forcibly re-focuses the sidebar. The production
  `PlainTextEditor` requests first-responder status when it is created; sidebar
  rename/delete shortcuts only run while the sidebar owns focus.
- File-tree enumeration skips generated/build/vendor directories (`build`,
  `DerivedData`, `.build`, `node_modules`, `.git`) to avoid indexing thousands of
  derived files and installing unnecessary filesystem watchers.
- Sidebar keyboard handling uses the current SwiftUI `onKeyPress(_:phases:action:)` API. The delete handler reads Command/Option from `KeyPress.modifiers`, so Command-Option-Delete is handled distinctly from Command-Delete.
- `Return` renames the selected sidebar item. `Command-Delete` asks to move the
  selected item to macOS Trash. `Command-Option-Delete` asks for permanent
  deletion. Both deletion paths explain the effect on unsaved open tabs.
- The embedded shell remains a real `zsh` login shell in a PTY. This pass adds
  terminal-style word navigation/deletion, line navigation, scrollback navigation,
  and tab/split navigation shortcuts.
- Simulation indexes the nearest HDL project containing source and testbench
  folders rather than treating a workspace of sample projects as one design.
  This avoids duplicate module/testbench candidates from sibling samples.
- Generated simulation build and waveform paths are constrained to the selected
  HDL project and configured waveform directory. A testbench cannot direct the
  IDE to overwrite a source file or generate a waveform outside the Clean scope.
- Clean removes `build/sim` and `.vcd`/`.gtkw` files in the configured waveform
  directory, then clears matching waveform state, simulation logs, and Icarus
  diagnostics. It does not clean FPGA outputs or arbitrary project files.
- Process execution closes the parent's duplicate pipe-write handles, handles a
  stop requested during process launch, and clears the current simulation handle
  on all exit paths.
- The bundled sample verification script now uses the actual sample source
  paths and preserves pre-existing demo waveforms while testing.
- Removed an unreferenced duplicate editor-find/replace source and obsolete
  `AppState` backup snapshots from this clean delivery tree.

## Keyboard reference

### Sidebar

| Shortcut | Action |
|---|---|
| `Return` | Rename selected item |
| `Command-Delete` | Move selected item to Trash (confirmation) |
| `Command-Option-Delete` | Delete selected item permanently (confirmation) |

### Integrated terminal

| Shortcut | Action |
|---|---|
| `Command-T` | New terminal tab |
| `Command-D` | Split terminal |
| `Command-Shift-D` | Close focused split pane |
| `Command-Shift-[` / `Command-Shift-]` | Previous / next terminal tab |
| `Command-K` | Clear terminal view and ask shell to repaint |
| `Command-C` | Copy selected terminal text |
| `Control-C` | Send interrupt to the running foreground process |
| `Command-Shift-C` | Copy all terminal output |
| `Command-Left` / `Command-Right` | Beginning / end of command line |
| `Option-Left` / `Option-Right` | Move by word (Meta-b / Meta-f) |
| `Option-Delete` | Delete previous word |
| `Option-Forward-Delete` | Delete next word |
| `Command-Up` / `Command-Down` | Scroll to start / end of terminal output |
| `Control-A` through `Control-Z` | Send the corresponding control character |

## Terminal implementation limit

The terminal uses a real PTY-backed `zsh`, but its in-app transcript is drawn by
an intentionally small ANSI screen model. It handles common line-oriented shell
cursor/erase sequences and bracketed paste; it is **not** a complete VT100/xterm
emulator. Full-screen terminal applications (for example `vim`, `top`, `less`),
alternate-screen mode, and full ANSI color/style handling are not supported.
Therefore this update improves macOS-like interaction and shortcuts but does not
claim feature parity with Terminal.app. Full parity requires replacing the
custom screen model with a maintained VT emulator and validating it on macOS.

## Verification performed in this environment

- All Swift source files passed `swiftc -parse`.
- The `VerilogIDECore` package built and all 11 unit tests passed on Linux using a
  temporary `CryptoKit` API shim. The tests do not exercise SHA-256 behavior; the
  shim is not included in the delivered project.
- All shell scripts passed `bash -n`.
- `Scripts/verify_samples.sh` is prepared to test the bundled Icarus examples,
  but could not be executed here because `iverilog` and `vvp` are not installed.
- A native macOS/Xcode app build, SwiftUI runtime focus behavior, and actual
  Icarus/GTKWave process execution still need to be verified on a Mac.

## Install

Run the included installer from the extracted update directory:

```bash
Scripts/install_update.sh "$HOME/desktop/projects/VerilogIDE_Native_Xcode"
```

The installer creates a timestamped sibling backup before overlaying the update.
