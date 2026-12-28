# Simulation guide

[Documentation home](index.md) · [Quick start](quick-start.md) · [Waveforms](waveform-viewer.md)

## Design, testbench and simulator

The design (DUT, device under test) defines the circuit. A testbench is HDL
that instantiates the design, drives its inputs and observes or asserts the
outputs. Icarus compiles the HDL and VVP runs the compiled simulation.
A successful compiler/run status alone does not prove a design is correct;
add assertions or compare output with an expected truth table.

## Run a project

1. Open an enclosing project folder containing the HDL source and testbench.
2. Select a .v or .sv design/testbench tab. In Settings > Simulation confirm
   the project path. Leave Top module and Ordered sources blank at first.
3. Save, then press Run (Command-R). Choose the desired candidate in any
   testbench or design-source chooser. Multiple matching modules can require
   an explicit choice; auto-detection is heuristic.
4. Read Simulation and Problems. Stop (Command-period) requests cancellation.
   A testbench should finish using `$finish`; avoid indefinite loops unless
   deliberately testing cancellation/timeout.
5. If waveform output is needed, use the Signals panel or [GTKWave](waveform-viewer.md).

If no testbench is detected, the app can offer Create Testbench Template.
Review and complete the resulting stimulus. If there is no project DUT,
a standalone testbench may still run; Icarus reports unresolved module
references. If the configured top is missing or ambiguous, fix Settings.

## Per-project configuration

Settings > Simulation shows the active simulation project path (or defaults).
Use Save for Project; Use Defaults removes its override. Choose Defaults for all projects to edit the fallback even with a project open. See [settings](settings.md)
for all fields. For the included MUX, an explicit source order would be
`src/mux/mux2.v testbench/mux2_tb.v` and Top module `mux2_tb`.
For paths with spaces, enclose the path in straight double quotes.
Settings tokenize arguments but do not invoke a shell or expand globs.
Only use trusted compiler flags, include directories and HDL.

By default the IDE saves all files before simulation and cancels if a save
fails. If you disable that option, unsaved edits are not part of the run.
Default waveform directory is `simulation`; compilation defaults to 120 seconds and runtime to 60 seconds.
Use **Runtime → VVP plusargs** for arguments such as `+SEED=42`. The
testbench must read them, for example with `$value$plusargs`.

VVP can exit successfully after `$error`. The IDE checks captured output for
line-leading failure markers such as `ERROR:`, `FATAL:` and `FAIL:`. See
Problems for located messages. Custom messages, suppressed output and other
simulator formats may go undetected. Use `$fatal` for hard failures.

## Output and runtime files

The runtime starts in a fresh directory beside the waveform output
directory, not directly in your project root or the waveform folder. For a
default project layout, `../programs/data.hex` can still refer to a sibling
project directory; `simulation/data.hex` is not automatically copied into
the runtime. Review the log for actual run paths and additional retained
files. Use a single literal relative `$dumpfile` path without parent
components. Output is published only after validation; when the destination
cannot be identified as an owned output, a run-specific `wave-<run>.vcd`
may be used instead of overwriting an existing file.

The IDE may ask whether to run without waveform or Generate dump wrapper &
run when dump calls are missing. The generated wrapper is separate HDL and
does not edit your original testbench. See [waveforms](waveform-viewer.md).

## Reproduce the CLI flow

Use the checked-in fixture script from repository root:

```sh
Scripts/verify_samples.sh
```

It makes a temporary copy of source fixtures, checks successful MUX and AND
VCD generation, expected compiler failure for invalid HDL, candidate fixture
structure, missing-dump wrapper generation and five self-checking SystemVerilog exercises. It does not assert every HDL
output or exercise the app UI. The [tutorials](tutorials/basic-circuits.md)
explain manual predictions and a safe learning exercise.

The IDE is for simulation; synthesis, timing closure and physical hardware
programming are out of scope for this release.
