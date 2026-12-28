# Keyboard shortcuts

[Documentation home](index.md) · [User guide](user-guide.md)

Command = Cmd (⌘), Option = Alt (⌥), Shift = ⇧, Control = Ctrl (⌃).
Use the menu as a fallback for keys intercepted by macOS or other apps.
These are implemented bindings from the audited source; physical keyboard
and keyboard-layout acceptance is still pending for some combinations.

## App and navigation

| Shortcut | Action |
| --- | --- |
| Command-N | New Verilog File |
| Command-O | Open File |
| Command-Shift-O | Open Folder |
| Command-S / Command-Shift-S | Save / Save All |
| Command-W | Close the auxiliary window, active editor tab or focused terminal pane |
| Command-R | Run simulation |
| Command-period | Stop process |
| Command-Shift-W | Open Waveform |
| Command-comma | Open Settings |
| Command-B | Show or hide Explorer |
| Command-Option-L | Go to line |
| Command-J | Toggle bottom panel |
| Command-Shift-P | Command palette |
| Command-Shift-F | Find in Files |
| Command-T | New terminal |
| Control-Shift-backtick | New terminal (Go menu alternate) |

## Editor focus

| Shortcut | Action |
| --- | --- |
| Control-Space | Completion |
| F12 or Command-Option-G | Go to module definition (HDL) |
| Command-F | Find / replace bar |
| Command-G / Command-Shift-G | Next / previous match when Find is open |
| Tab / Shift-Tab | Indent / outdent |
| Command-/ | Toggle HDL comments |
| Option-Up / Option-Down | Move selected line block |
| Command-Shift-D | Duplicate selected lines |
| Command-L | Select current line |
| Option-Delete | Delete previous word on current line |
| Command-= / Command-minus / Command-0 | Increase / decrease / reset editor zoom |
| Command-Z / Command-Shift-Z | Native undo / redo |

## Explorer focus

| Shortcut | Action |
| --- | --- |
| Left / Right | Collapse / expand the selected folder |
| Return | Rename selected item |
| Command-C / X / V | Copy, cut or paste files |
| Command-D / A | Duplicate selection or select visible items |
| Command-Delete | Move selected item to Trash, with confirmation |
| Command-Option-Delete | Permanently delete selected item, with confirmation |

Click Explorer first for its shortcuts. Choose Trash rather than permanent
deletion where possible and check the confirmed targets. Use a spare project
when testing.

## Terminal focus

| Shortcut | Action |
| --- | --- |
| Command-D / Command-Option-D | Split side by side / above and below |
| Command-Shift-D or Command-W | Close focused split pane |
| Command-Shift-[ / Command-Shift-] | Previous / next terminal tab |
| Command-F | Find in scrollback snapshot |
| Command-K | Clear terminal view outside full-screen programs |
| Command-C | Copy selected text |
| Command-Shift-C | Copy selected pane's scrollback |
| Control-C | Interrupt foreground process |
| Command-Left / Command-Right | Beginning / end of command line |
| Option-Left / Option-Right | Move by word |
| Option-Delete / Option-Forward-Delete | Delete previous / next word |
| Command-Up / Command-Down | Scroll to start / end of output |

Some control characters and editing sequences are interpreted by the
running shell or terminal program, not the app. In a full-screen terminal
program, prefer that program's own controls.
