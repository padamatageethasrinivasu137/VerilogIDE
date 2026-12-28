# Project and file management

[Documentation home](index.md) · [Simulation](simulation.md)

## Create a new project

Choose File > New Project, enter a name (e.g. `my_gate`), choose a parent
directory outside the VerilogIDE checkout and select a language. Check the
filenames in the preview, then click Create. A Verilog example looks like this.

```text
my_gate/
  src/my_gate.v
  testbench/my_gate_tb.v
  simulation/
  README.md
```

The SystemVerilog option uses `.sv`. The starter checks all four AND-gate
input combinations. Look for `PASS: all four input combinations`. Change
the expected result and stimulus when you replace the starter design.
Existing folders are never forced into this layout. The app refuses to
create a new project over an existing directory.

## Open and organize an existing project

Use **File → Open Folder** (⇧⌘O) to open the enclosing project, or choose
Open Recent to return to one. Simulation looks for the nearest HDL project.
Keep `src/` and `testbench/` under the same parent so the compiler can find
both the design and the testbench. For a custom layout, review the
[source order and include paths](simulation.md) before running.

### Open a single file

Choose **File → Open File** (⌘O) or, in Finder, Control-click a file and
choose **Open With → VerilogIDE**. Version 1.1 registers as an alternate
handler, so double-clicking may still open your usual editor. If VerilogIDE
is missing from the list, launch your installed copy and use ⌘O.

| File | What to do next |
| --- | --- |
| `.v` or `.sv` | Select the design or its testbench in the editor and press ⌘R to run a trusted project. |
| `.vh` or `.svh` | Edit the header, then select the source or testbench that includes it before running. |
| `.vcd` | Inspect the existing dump in [Signals](waveform-viewer.md). Opening a dump does not rerun the design. |

### Manage files in Explorer

Right-click a folder in Explorer or use File to create a Verilog file,
SystemVerilog file, testbench, header or text file. Confirm the destination
folder shown in the prompt. Use File Operations > Import Copies to copy
external files instead of relocating originals. Copy, Cut, Paste Files,
Duplicate and Rename work on selected Explorer items. Cut is session-local;
pasting external clipboard URLs copies rather than moves. Review the file
operation's target, especially with multiple selections. Hidden workspace
files can be toggled via File Operations.

Select a file and press Return while Explorer has focus to rename. Use
Move to Trash when possible; permanent deletion is irreversible after
confirmation. Avoid both on important unsaved files. A rename changes the
filename, not the HDL module name; update design references deliberately.

## Save and recover

Command-S saves the active tab; Command-Shift-S saves all. File > Save As can
save to a different path. If there is a disk conflict, preserve your edits
separately before deciding whether to reload or replace a file. Do not use
Reload from Disk to discard important changes accidentally.

If the app crashes or a previous buffer is missing, use File Operations >
Recover Unsaved Documents. Review the list before Restore. Recovered
snapshots appear as unsaved editor text and restoration itself does not
overwrite original disk files; already-open paths are skipped. Save a
separate copy first if the disk content changed. Recovery is not a substitute
for backups or version control.

## Clean generated files

Stop simulation and close external tools that could be writing outputs.
Choose Build > Clean Simulation Files (toolbar Clean) and inspect every
listed file. Cancel if anything is unexpected. Clean permanently removes
approved entries that match local ownership records from up to 128 runs;
it excludes changed/unrecognized entries and open files. The separate
Build > Review Legacy Simulation Files action uses content recognition,
which can also match files produced outside the IDE. Use it particularly
carefully. It is not a general project reset.

Settings > Simulation > Runtime can keep 1–100 verified compiler builds
per project (off by default, initially 10 when enabled). It removes eligible unchanged older compiler
binaries/wrappers and empty run folders after a successful run. It does not
cap total disk space or remove all historical output.

Work with disposable copies for file, recovery and cleaning experiments.
These flows have regression evidence but owner acceptance and external-tool
coordination checks remain in [the acceptance ledger](../checklist.md).
