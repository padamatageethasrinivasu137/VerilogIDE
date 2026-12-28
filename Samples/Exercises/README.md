# Five self-checking RTL projects

[Install the IDE](../../docs/installation.md) · [First project](../../docs/first-project.md) · [All tutorials](../../docs/tutorials/basic-circuits.md)

Each folder is an independent SystemVerilog project. Copy one folder to a
working directory, open the copy with **⇧⌘O**, select its testbench, and
press **⌘R**. Use SystemVerilog 2012. Keep automatic source detection on
and look for `PASS` followed by the folder name in **Simulation**.

| Project | Testbench | What to check |
| --- | --- | --- |
| [Half adder](half_adder/src/half_adder.sv) | [half_adder_tb](half_adder/testbench/half_adder_tb.sv) | Predict the sum and carry for all four input pairs. |
| [Full adder](full_adder/src/full_adder.sv) | [full_adder_tb](full_adder/testbench/full_adder_tb.sv) | Trace carry through two half adders across source files. |
| [Counter](counter/src/counter.sv) | [counter_tb](counter/testbench/counter_tb.sv) | Observe synchronous reset, wraparound and enable. |
| [Sequence detector](sequence_fsm/src/sequence_fsm.sv) | [sequence_fsm_tb](sequence_fsm/testbench/sequence_fsm_tb.sv) | Count overlapping occurrences of 101. |
| [ALU](alu/src/alu.sv) | [alu_tb](alu/testbench/alu_tb.sv) | Check four operations across 1,024 input and operation combinations. |

## Counter walkthrough

From the repository root, run these commands in Terminal. They copy only
the HDL into a new temporary directory and print the folder to open.

```sh
lab="$(mktemp -d "$HOME/verilogide-counter.XXXXXX")"
cp -R Samples/Exercises/counter/src Samples/Exercises/counter/testbench "$lab/"
printf '%s\n' "$lab"
```

Open that folder in VerilogIDE and run `testbench/counter_tb.sv`. The
testbench sets WIDTH to 3. In **Signals → Trace**, choose Unsigned and
inspect `q`. At 30 ns it should read 2. At 80 ns it reads 7 and at 90 ns
it has wrapped to 0. It holds 2 after enable goes low at 110 ns.

If discovery needs help, set **Top module** to `counter_tb` and **Ordered
sources** to `src/counter.sv testbench/counter_tb.sv`. Save for this project.

## Compare the same test in a shell

With Icarus installed, run this in the same Terminal session. The command
creates a separate directory for compiler output and the waveform.

```sh
(
  cd "$lab" || exit 1
  mkdir manual && cd manual || exit 1
  iverilog -g2012 -s counter_tb -o counter.vvp ../src/counter.sv ../testbench/counter_tb.sv &&
    vvp counter.vvp
)
```

Expect `PASS counter` and `manual/counter.vcd`. Open the VCD with
**File → Inspect Waveform**. To repeat the shell example, make a fresh
working copy. To check all five projects and the other fixtures, run
`Scripts/verify_samples.sh` from the repository root. Its success summary
is `passed=11 failed=0`. One fixture deliberately exercises a compiler error.
