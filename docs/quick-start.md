# Run your first Verilog simulation

[Documentation home](index.md) · [Installation](installation.md)

You will run a two-input multiplexer (MUX). A MUX selects one input using a
control signal. The design describes hardware; the testbench provides
stimulus and observes how the hardware responds. No physical chip or FPGA
is required.

## 1. Copy the example

Use a spare folder outside the repository so your edits, waveforms and
history do not affect the checked-in examples. From the VerilogIDE checkout:

```sh
workspace="$(mktemp -d "$HOME/verilogide-learning.XXXXXX")"
mkdir -p "$workspace/mux2_demo/simulation"
cp -R Samples/mux2_demo/src Samples/mux2_demo/testbench "$workspace/mux2_demo/"
open "$workspace"
```

Keep this path. Finder opens to the temporary-named learning directory, which
is not automatically deleted. Inside VerilogIDE choose File > Open Folder
(Command-Shift-O) and select its `mux2_demo` subfolder.

## 2. Read the design

Open [src/mux/mux2.v](../Samples/mux2_demo/src/mux/mux2.v) in Explorer.
Its core statement is:

```systemverilog
assign y = sel ? a[1] : a[0];
```

`a` is a two-bit vector; `sel` is the one-bit select input and `y` is the
one-bit output. When `sel` is 0, output is `a[0]`. When it is 1, output is
`a[1]`. This sample uses SystemVerilog syntax (`logic`) even though its
filename ends in .v. Keep Language at SystemVerilog 2012.

## 3. Run the testbench

Open [testbench/mux2_tb.v](../Samples/mux2_demo/testbench/mux2_tb.v).
Keep the active tab on that file, check Settings > Simulation is for this
project and leave Top module and Ordered sources blank for automatic
selection. If options differ from defaults, review them before running.

Press Run (Command-R in VerilogIDE). If asked to choose a testbench, select
`mux2_tb`. The testbench toggles a clock every 5 ns, changes inputs at rising
edges and uses `$monitor` to print changes. The final `$finish` ends simulation.

## 4. Read the results

- Simulation: look for compiler/runtime messages and monitor lines such as
  `t=... a[0]=... a[1]=... sel=... y=...`. Values vary with the stimulus.
- Problems: select any diagnostic with a file location to jump to that line.
- Choose **Signals**, check the signals to inspect, then select **Trace**. Use **Fit** to see the whole time range.
- The expected first successful waveform under default settings is
  `simulation/waveform.vcd`. An existing unknown destination may produce a
  different run-specific name.

The existing fixture check verifies compilation, simulation and a nonempty
VCD with an end-of-definitions marker. It does not assert every MUX output.
Compare the printed values or waveform with the selection rule yourself.
See [the waveform guide](waveform-viewer.md) for reading the timeline.

## 5. Make your first edit

Follow the [student exercise](TRY_IT.md) to insert two deterministic
stimuli, then save and rerun. Predict the output before looking at the result.
Try the [AND-gate exercise](tutorials/basic-circuits.md) next.

The walkthrough is source-reviewed and based on the existing CI-tested
fixture. A new user's physical Mac walkthrough and updated screenshots are
still pending. If the app behaves differently, stop at the first unexpected
step and see [troubleshooting](troubleshooting.md).
