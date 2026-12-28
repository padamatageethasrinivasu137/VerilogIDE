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
- The integrated terminal runs the macOS account login shell in a PTY.
  Each tab retains a selected pane. Splitting sets the direction for that tab.
- Simulation indexes the nearest HDL project containing source and testbench
  folders rather than treating a workspace of sample projects as one design.
  This avoids duplicate module/testbench candidates from sibling samples.
- Simulation snapshots project preferences before indexing. The runtime uses
  a fresh output directory. Publication checks file identity and preserves
  unknown destinations. External HDL and compiler flags must be trusted.
- Clean previews outputs with matching local receipts. The separate Build
  menu action reviews legacy artifacts and empty output folders.
  It rechecks identity before removal, skips open files and preserves logs,
  diagnostics and history. Optional per-project retention limits compiler
  builds to ten when older items remain eligible. Advisory locks coordinate
  participating IDE processes. Close external simulators before cleaning.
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
| `Command-D` | Split side by side |
| `Command-Option-D` | Split above and below if available to the app (also accessible through the toolbar) |
| `Command-F` | Search a snapshot of the focused pane |
| `Command-Shift-D` | Close focused split pane |
| `Command-Shift-[` / `Command-Shift-]` | Previous / next terminal tab |
| `Command-K` | Clear terminal view and ask shell to repaint |
| `Command-C` | Copy selected terminal text |
| `Control-C` | Send interrupt to the running foreground process |
| `Command-Shift-C` | Copy the selected pane’s scrollback |
| `Command-Left` / `Command-Right` | Beginning / end of command line |
| `Option-Left` / `Option-Right` | Move by word (Meta-b / Meta-f) |
| `Option-Delete` | Delete previous word |
| `Option-Forward-Delete` | Delete next word |
| `Command-Up` / `Command-Down` | Scroll to start / end of terminal output |
| `Control-A` through `Control-Z` | Send the corresponding control character |

## Terminal integration

SwiftTerm renders a persistent AppKit view per shell. The IDE owns forkpty,
bounded DispatchIO reads, ordered writes, resizing and child reaping. The
terminal settings tab selects a fixed-pitch font and 9–28 pt size. Open
Terminal Here starts a new shell. Selecting files leaves existing shells
in their current directories. Closing a terminal hangs up the PTY and signals
only its owned shell. Intentionally detached jobs may outlive that shell.

## Native verification

After the Debug build, run `Scripts/verify_terminal.sh` in a logged-in macOS
desktop session with a zsh account, Python 3, Git, Vim, nano or Pico and top.
The probe compiles the application sources with its own entry point against
the Debug package objects, opens a temporary test window and uses disposable
working directories. It does not install or replace the application.
The probe also runs Icarus and exercises the native Clean dialog in a temporary
project. Run `VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh` with a logged-in
desktop to include a real GTKWave launch, rerun and focus check. It only asks
a verified child viewer to quit. The check covers same-path stale warnings, clean reopen and a second VCD. Never trigger live reload. The [test matrix](TESTING.md) separates native checks from CI. See report.md for coverage and limitations.

## Legacy source overlay

For normal builds and app updates follow [installation](docs/installation.md).
The command below overlays an extracted source archive onto an existing checkout and clears build caches. Use only on a disposable copy.

```bash
Scripts/install_update.sh "$HOME/desktop/projects/VerilogIDE_Native_Xcode"
```

The installer creates a timestamped sibling backup before overlaying the update.
