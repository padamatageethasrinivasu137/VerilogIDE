# Workspace and editor guide

[Documentation home](index.md) · [Keyboard shortcuts](keyboard-shortcuts.md)

## Workspace tour

![Native workspace with the mux2 testbench and Problems panel](sample-workspace.png)

This capture shows the development build’s content area. The macOS toolbar sits above it.

| Area | Purpose |
| --- | --- |
| Explorer | Open folders, browse files, select items for file operations |
| Editor | Open several files in tabs, edit HDL with line numbers, highlighting and navigation |
| Toolbar | Explorer toggle, Run, Stop, Waveform, Clean, Panel and Settings |
| Bottom panel | Terminal, Problems, Simulation and Signals |
| More panels menu (ellipsis) | Tool Output, Simulation History and Find in Files |
| Status bar | Active state, cursor line/column and diagnostic/recovery information |

Choose File > Open Folder or New Project to start. Drag the vertical divider
between Explorer and editor to resize Explorer; double-click it for automatic
width. The Explorer toggle hides/shows the left pane. Drag the horizontal
divider to resize the bottom panel (double-click to reset). Command-J toggles
the bottom panel.

You can also use Finder’s **Open With → VerilogIDE** for `.v`, `.vh`,
`.sv` and `.svh` text files. A `.vcd` opens in the native waveform viewer.
Use **Open Folder** for projects with multiple dependencies. Choose a source
or testbench tab to run a simulation. Header files are included by source files.

## Editing HDL

Open a .v or .sv file. The editor supports syntax highlighting, line numbers,
HDL indentation, bracket editing, completion (Control-Space), module
definition navigation (F12 or Command-Option-G) and find/replace
(Command-F while editor focused). Completion and definition navigation are
project-index-based aids, not a complete language server or compiler.
A large document can display a warning that syntax coloring and advanced
lexical editing are limited.

The editor disables macOS smart quote, smart dash and automatic text
substitutions. Use straight ASCII apostrophes and double quotes in HDL code,
e.g. `4'hD` and `$display("ok");`. Existing Unicode comments and pasted
Unicode are not silently rewritten. Save a file and reopen it to verify any
problematic punctuation. See the [shortcut reference](keyboard-shortcuts.md).

## Bottom panel

- Terminal: real account login shell, not a simulated command window.
- Problems: compiler/tool diagnostics; select a row with a file location.
- Simulation: compiled/run output and current or previous waveform status;
  Copy All copies simulation log text, Clear clears it.
- Choose **Signals** to filter and order VCD signals. Switch to **Trace** to inspect values at a shared cursor. GTKWave is optional. Clearing the panel keeps the file.
- Tool Output: additional tool logs.
- Simulation History: records for the project; clearing history is a separate
  action from cleaning files.
- Find in Files: search project files including unsaved edits. Choose a matching line to select its first match.

The eraser clears the current panel's relevant state; check the panel first.
To remove generated files, use [reviewed Clean](project-management.md#clean-generated-files)
rather than a log clear.

## Integrated terminal

Press Command-T for a new shell; right-click a project item and choose
Open Terminal Here to launch another shell at that location. Selecting a
different editor file does not change existing shells' current directories.
Use `pwd` to see the directory. Split side by side or above and below using
Terminal menu items or buttons; there can be at most four panes in a tab.
The latest split direction applies to the whole tab.

Click a pane before typing. Command-F finds in a read-only snapshot of that
pane's scrollback; reopen Find for more recent output. Command-C copies
selected text; Control-C sends an interrupt to the foreground process.
Command-W closes the focused terminal pane rather than an editor tab.
Closing a shell hangs up its PTY; intentionally detached jobs can survive.
Run trusted commands only: the terminal has your account permissions.

See [Settings](settings.md) and [project management](project-management.md).
Physical shortcuts, terminal behavior in full-screen programs and all
accessibility checks are not claimed universally verified; consult
[the verification record](../report.md).
