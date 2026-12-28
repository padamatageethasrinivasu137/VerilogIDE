# From an AND gate to your first debugging session

[Install VerilogIDE](installation.md) · [Documentation](index.md) · [Next circuit](quick-start.md)

You will create a two-input AND gate, check every possible input and track
down two different mistakes. Use a new folder for this exercise.

## 1. Create the project

1. Open **VerilogIDE → Settings → Tools** and click **Detect Tools**. Check
   that both Icarus Verilog and VVP are present. If either is missing,
   [check the paths](installation.md#3-verify-tools-inside-verilogide).
2. In **Simulation → Behavior**, turn off automatic GTKWave launch to work
   entirely in the built-in viewer. Keep **Save all open files before running**
   enabled. Save or close any unrelated work first.
3. Choose **File → New Project**. Enter `gate_lab`, choose **SystemVerilog**,
   pick a parent directory and click **Create**. If that folder already
   exists, choose a different name. The generated filenames follow your choice.

| File or folder | What it does |
| --- | --- |
| `src/gate_lab.sv` | The circuit. The statement `assign y = a & b;` continuously drives the output. |
| `testbench/gate_lab_tb.sv` | Drives inputs, checks the answer and records signal changes. |
| `simulation/` | Receives the waveform after a successful run. |
| `README.md` | Notes for this project. |

## 2. Predict and run

An AND gate outputs 1 only when both inputs are 1. The testbench tries
one combination every 10 ns. Press **⌘R** with the design or its testbench
selected. In the **Simulation** panel look for `PASS: all four input combinations`.
If the wrong testbench runs, check **Settings → Simulation → Compilation**.
Leave Top module and Ordered sources empty for this exercise.

Open **Signals**, select `a`, `b` and `y` under `gate_lab_tb`, then choose
**Trace → Fit**. Click near the middle of each interval to read the values.

| Time | Cursor tick at 1 ps | a | b | Expected y |
| --- | ---: | ---: | ---: | ---: |
| 5 ns | 5,000 | 0 | 0 | 0 |
| 15 ns | 15,000 | 0 | 1 | 0 |
| 25 ns | 25,000 | 1 | 0 | 0 |
| 35 ns | 35,000 | 1 | 1 | 1 |

The 40 ns recording is normally saved as `simulation/waveform.vcd`.
Check the displayed timescale before converting ticks to nanoseconds.

## 3. Diagnose two failures

**A compile error.** In the design, change `a & b` to `a & missing_b`.
Save and run. Open **Problems** and click the diagnostic containing a line
number. It should take you to the source. Restore `a & b`, save and rerun.

**A logic error.** Change `a & b` to `a | b`. This expression compiles.
Run again and look for `AND mismatch` in the Simulation log. The first
disagreement occurs for a = 0 and b = 1. Restore the AND expression and
rerun until the four checks pass.

A **Previous run** label means the trace belongs to an earlier run. GTKWave
can also hold an old trace in memory. Close that window and reopen the
latest VCD from Signals. See [waveform troubleshooting](waveform-viewer.md#if-the-waveform-seems-stale).

## 4. Move to your own RTL

Use **⇧⌘O** to open the folder containing both the design and testbench.
Choose **Settings → Simulation** and check the project path. Supply an
explicit testbench top and source order if automatic discovery chooses
the wrong files. Click **Save for Project**. These settings are local
to this Mac, so record them in your project README for teammates.

For a clocked example, try the [counter](../Samples/Exercises/README.md).
See [file recovery and cleanup](project-management.md) before deleting
outputs or resolving a conflict with another editor.
