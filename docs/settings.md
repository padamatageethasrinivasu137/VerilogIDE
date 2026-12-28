# Settings reference

[Documentation home](index.md) · [Simulation](simulation.md)

Open Settings with ⌘, or the toolbar. Preferences stay on this Mac.
Compilation and Runtime require an explicit save. Other panes and Behavior
take effect immediately, with the new-session exceptions below.

## General

Choose System, Light or Dark. Reset Panel Sizes shows both panels and restores
their sizing defaults. Set a default folder and Verilog or SystemVerilog for
new projects. Choose whether to reopen folders, restore tabs and positions,
reveal active files and include hidden files. Clearing recent folders leaves
files on disk.

An orderly quit can preserve up to 32 saved workspace documents and restore
up to 32 MiB of content, plus expansion and panel state. Unsaved recovery
takes precedence over reopening tabs. If you quit while recovery is pending
and have no workspace documents open, the previous saved session is retained. Check **File Operations → Recover
Unsaved Documents** before editing if a recovery notice appears.

## Editor

Pick a monospaced font, preview it and set 8–32 pt. Reset returns to the
system monospaced font at 13 pt. Toggle the line gutter and wrapping.
Choose spaces or tabs and 1–8 columns per indent. Smart indentation enables
optional completion of new begin, case and module blocks. Bracket pairing
has its own switch. Changing indentation leaves existing text untouched.

## Terminal

Set the font (9–28 pt) and bell. Choose the account shell, zsh or bash,
and 1,000–50,000 lines of scrollback. These last two changes apply to new
panes. Existing jobs continue running.

## Simulation

Check **Settings for** and the project path. Choose **Defaults for all
projects** or the active project. **Save for Project** stores a local
override keyed by project path. **Save Defaults** edits shared values.
**Revert** discards pending edits. **Use Defaults** removes a saved project
override after confirmation. Save or revert before changing scope or
closing Settings. Copied projects may inherit different defaults.

### Compilation

- Use SystemVerilog 2012 (default), 2009 or 2005, or Verilog 2005 or 2001.
  Language coverage depends on Icarus.
- Leave Top module and Ordered sources blank for automatic discovery.
  For the MUX, use `mux2_tb` and `src/mux/mux2.v testbench/mux2_tb.v`
  to specify both explicitly. Include the testbench and dependencies.
- Example include directories are `include "shared headers"`. Try defines
  `DEBUG WIDTH=8` or the flag `-Wall`. Quote paths with spaces. There is
  no globbing or shell expansion. Use trusted flags only.
- Compile timeout defaults to 120 seconds. Both timeout controls offer
  5–3,600 seconds in five-second increments.

### Runtime

- Pass VVP plusargs such as `+SEED=42 +TRACE`. Runtime defaults to 60 seconds.
- Keep waveforms in a project subfolder, normally `simulation`. For missing
  dump commands, ask each time, generate a separate wrapper or run without
  adding a dump.
- Pruning is off by default. Opt in per project and keep 1–100 recent
  verified compiler builds (initially 10). After success only eligible
  unchanged binaries, wrappers and empty run folders are pruned. Waveforms,
  history and unknown files remain.

### Behavior

Save all open files before running is on by default. With it off, the
simulation uses disk content. There is no continuous overwrite of source
files. Control automatic Problems display, log following, native Trace
display, automatic external GTKWave launch and trace radix. Disable GTKWave
auto-launch to work entirely in the native viewer.

## Tools

Use Detect Tools to refresh installed versions. Choose a trusted executable
or enter its path and click Apply. Manual choices persist across detection.
Reset returns a tool to automatic detection. See [installation](installation.md)
and [troubleshooting](troubleshooting.md) for setup and missing tools.
