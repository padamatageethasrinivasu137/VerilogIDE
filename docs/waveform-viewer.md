# Inspect waveforms

[Documentation home](index.md) · [Simulation](simulation.md)

## What is VCD?

A Value Change Dump (VCD) is a text file containing signal declarations,
scopes and timestamped value changes. It records simulated digital logic,
not an analog voltage measurement. `0` and `1` are binary values;
`x` is unknown and `z` high impedance. A declaration such as
`1ns/1ps` in HDL identifies time unit and precision; use the VCD timescale
and the viewer's displayed units to interpret actual timestamps.

The included [MUX testbench](../Samples/mux2_demo/testbench/mux2_tb.v)
contains:

```verilog
$dumpfile("waveform.vcd");
$dumpvars(0, mux2_tb);
```

Use these inside an initial block. The first names the output; the second
requests the testbench hierarchy. Set the scope to your actual testbench
module. With missing dump calls, the IDE can generate a separate wrapper
or let you run without VCD. Inspect the Simulation log for the selected
policy and actual published path.

## Select signals

After a successful run open Signals in the bottom panel. Select the
checkboxes for clock, control inputs, data and outputs of interest.
Use Select All or Deselect All on the filtered list. Use Reorder and the up/down arrows to move signals. Duplicate logical names from
different scopes may be represented by a preferred shallower declaration;
the panel is not a complete hierarchical VCD browser. Clear resets the
active waveform list. It is not a disk-delete command.

## Read the native trace

Open **Signals → Trace** after a simulation or **File → Inspect Waveform**
for an existing VCD. Click or drag across a trace to place the shared
cursor. Read values beside the names. For a bus, choose Hex, Binary,
Signed or Unsigned. Unknown bits and high impedance can prevent numeric
conversion. The preview preserves logic states where a number is unavailable.

Zoom in around the cursor. Use Earlier and Later to pan, and Fit to
restore the time range. Multiply the tick by the displayed timescale.
For example, tick 30,000 at 1 ps is 30 ns. A time-zero dump can still
have useful initial values.

![Native trace for mux2](sample-trace.png)

The reader limits the preview to 100,000 changes or 4 MiB of stored value
text. At a cutoff the viewer stops inferring values. Large headers (over
32 MiB) and unsupported VCD records may be rejected. Use an external
viewer for the complete recording. Inspect only trusted files.

## Plot in GTKWave

Install GTKWave separately and set its executable/application path in
Settings > Tools if automatic detection does not find it.
After a valid VCD, click GTKWave in Signals, Waveform in the toolbar, or
Build > Open Waveform (Command-Shift-W). The IDE can also launch GTKWave
automatically after success (Settings > Simulation > Behavior). Inspect the rising/falling
edges and the displayed time range in the external viewer. Use GTKWave's
own controls for zoom, signal radix and cursors. The IDE can prepare up to 400 selected signals for GTKWave.

For `mux2_demo`, inspect `clk`, `sel`, `a[1:0]` (or separate bits)
and `y`. Compare y to the input selected by sel after signals settle.
The clock toggles every 5 ns. At the deterministic stimuli in
[Try it](TRY_IT.md), y should be 0 for sel=0 with a=2'b10 and 1 for sel=1.

## If the waveform seems stale

A **Previous** label means the displayed file is from an earlier run; it
does not prove the latest compile/run emitted a waveform. Check the
Simulation log and file name. A run-specific path is possible when the
standard destination is not verified as owned. If GTKWave is already open at that path, the IDE tries to bring it forward.
It can still display earlier transitions or an earlier signal selection. A
warning identifies this case. Check the fresh native trace first. Close
the old viewer, then choose GTKWave again to see the new VCD. The IDE
avoids live reload because it crashed a tested macOS GTKWave 3.4.0 build.
Detached launchers and independently opened windows may evade tracking.

If you switch projects during a run, the notice stays with the project
that produced the VCD. Return to that project's Signals panel to inspect
it. **Waveform actions → Read VCD Again** checks the file and the tracked
viewer without sending commands to GTKWave. The notice stays visible
while a tracked viewer has the older file. After closing that viewer,
reread the VCD or open it in a fresh GTKWave window to clear the notice.
See [troubleshooting](troubleshooting.md).
