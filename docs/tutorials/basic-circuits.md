# Learn with two included circuits

[Documentation home](../index.md) · [Quick start](../quick-start.md)

Use a spare copy of [mux2_demo](../../Samples/mux2_demo). Both circuits are
existing repository fixtures compiled/run by `Scripts/verify_samples.sh`.
The truth tables below are expected values derived from the HDL; the current
fixture script checks nonempty VCDs and declarations, not truth table
assertions. Observe and compare the results yourself.

## Exercise 1 — AND gate

Open [andgate.v](../../Samples/mux2_demo/src/mux/andgate.v). Its design
assigns `y = a & b`. The output is high only when both inputs are high.

| a | b | Expected y |
| --- | --- | --- |
| 0 | 0 | 0 |
| 0 | 1 | 0 |
| 1 | 0 | 0 |
| 1 | 1 | 1 |

Open [and_gate_tb.v](../../Samples/mux2_demo/testbench/and_gate_tb.v)
and select it as the active file. Use automatic detection or set the
top to `and_gate_tb`. The existing testbench drives `{a,b} = i` for
i = 0..3, waiting 10 ns between assignments, then finishes. With default
settings and no conflicting existing file, the requested VCD is
`simulation/and_gate.vcd`.

| Simulation interval | a | b | Expected y after settling |
| --- | --- | --- | --- |
| 0–10 ns | 0 | 0 | 0 |
| 10–20 ns | 0 | 1 | 0 |
| 20–30 ns | 1 | 0 | 0 |
| 30–40 ns | 1 | 1 | 1 |

Run and inspect a, b and y in Signals → Trace or GTKWave. The testbench does not print a truth
table by default; the waveform is the evidence to inspect. At a transition,
read the settled value immediately after the event.

## Exercise 2 — 2:1 multiplexer

Open [mux2.v](../../Samples/mux2_demo/src/mux/mux2.v) and its
[mux2_tb.v](../../Samples/mux2_demo/testbench/mux2_tb.v). The existing
testbench uses a clock and random stimulus and prints monitor messages.

For a fixed a=2'b10, predict y=0 at sel=0 and y=1 at sel=1. Follow
[Try it](../TRY_IT.md) to append those stimuli before the existing finish
statement, in a spare copy. Save, run and compare the displayed values.
The added lines are a manual exercise, not an automated regression fixture.

## Try from a terminal

From the VerilogIDE repository root, `Scripts/verify_samples.sh` verifies the
existing MUX and AND-gate fixtures using Icarus in temporary directories.
The checks passed at the [audited CI revision](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51788103183/job/160103080768).
The manual IDE walkthroughs for this documentation and the exercise edit
still need to be repeated on a physical Mac.

Next learning exercises (planned, not yet published/verified): half adder,
full adder, sequential counter, FSM and ALU with assertion-based testbenches.

## Five self-checking SystemVerilog exercises

Copy one [exercise folder](../../Samples/Exercises) to a temporary project.
Open that folder, leave automatic source discovery on, open the design under
`src` and press ⌘R. Expect `PASS` followed by the project name. Switch to
Signals → Trace and select the signals you predicted.

| Project | Check |
| --- | --- |
| [Half adder](../../Samples/Exercises/half_adder) | Four input combinations and carry |
| [Full adder](../../Samples/Exercises/full_adder) | Eight input combinations, with a separate half-adder source |
| [Counter](../../Samples/Exercises/counter) | A three-bit instance wraps from seven to zero, then holds at two |
| [Sequence FSM](../../Samples/Exercises/sequence_fsm) | Overlapping `101` matches in `10101101` |
| [ALU](../../Samples/Exercises/alu) | All 1,024 combinations of operation and two four-bit inputs |

To exercise failure handling in your disposable counter copy, change the
final hold check from `q !== 2` to `q !== 3`. Save and rerun. Follow the
failure location in Problems, restore 2 and run again. A previous waveform
is useful evidence of the earlier run only.
