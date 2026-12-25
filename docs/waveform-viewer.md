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
Use All/None, Reorder and the up/down arrows. Duplicate logical names from
different scopes may be represented by a preferred shallower declaration;
the panel is not a complete hierarchical VCD browser. Clear resets the
active waveform list. It is not a disk-delete command.

## Plot in GTKWave

Install GTKWave separately and set its executable/application path in
Settings > Tools if automatic detection does not find it.
After a valid VCD, click Open in Signals, Waveform in the toolbar, or
Build > Open Waveform (Command-Shift-W). The IDE can also launch GTKWave
automatically after success (Settings > General). Inspect the rising/falling
edges and the displayed time range in the external viewer. Use GTKWave's
own controls for zoom, signal radix and cursors. VerilogIDE does not
currently provide a native graphical waveform plot.

For `mux2_demo`, inspect `clk`, `sel`, `a[1:0]` (or separate bits)
and `y`. Compare y to the input selected by sel after signals settle.
The clock toggles every 5 ns. At the deterministic stimuli in
[Try it](TRY_IT.md), y should be 0 for sel=0 with a=2'b10 and 1 for sel=1.

## If the waveform seems stale

A **Previous** label means the displayed file is from an earlier run; it
does not prove the latest compile/run emitted a waveform. Check the
Simulation log and file name. A run-specific path is possible when the
standard destination is not verified as owned. The IDE attempts viewer reuse
and refresh for an existing waveform; not every GTKWave build acknowledges
a reload. If asked, use Reload Waveform in GTKWave and confirm the time
range and signal values changed. Close unrelated viewer windows manually.

A new waveform screenshot from the accepted Mac build and a full manual
viewer refresh/zoom walkthrough remain pending. See
[troubleshooting](troubleshooting.md) for missing GTKWave or invalid VCD.
