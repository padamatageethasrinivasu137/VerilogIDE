# Verifying VerilogIDE

Use a logged-in macOS desktop with full Xcode and Icarus on PATH. Run from
the repository root. The first build resolves SwiftTerm. Allow the foreground
checks to finish without moving focus. Keep real projects out of the test
directories. The tests create temporary fixtures.

```sh
CAPTURE_SAMPLE=1 Scripts/test_all.sh
Scripts/verify_terminal.sh
VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh
VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh build/VerificationDerivedData --workspace-only
Scripts/build_app.sh
codesign --verify --strict --deep build/VerilogIDE.app
```

| Check | What to inspect |
| --- | --- |
| `swift test --package-path Packages/VerilogIDECore` | File safety, editor and parser behavior, Icarus success and failure, limits, stop, history, cleanup, VCD reader and viewer tracking |
| `Scripts/verify_samples.sh` | Eleven independent Icarus checks, including expected compiler rejection and five self-checking exercises |
| `Scripts/test_all.sh` | Both preceding steps, Debug build, production editor, document lifecycle, project switch, Settings behavior, legacy selection and all five exercises through the app controller |
| `CAPTURE_SAMPLE=1` | Also saves workspace, simulation, Signals, Trace and Settings content captures under `build/`. Inspect them with the real macOS toolbar and window separately. |
| `Scripts/verify_terminal.sh` | After Debug, check interactive zsh, Git, Python, Vim, nano or pico, top, PTY and split focus, workspace and native dialogs. Require the completion marker. |
| `VERIFY_GTKWAVE=1` | Add real GTKWave launch, focus, background rerun, stale notices on returning to a project and rereading its VCD, fresh reopen and distinct windows. Only owned test viewers are closed. Avoid live reload. |
| `Scripts/build_app.sh` | Release configuration, license comparisons, no copied sample workspace and ad-hoc signature. The output stays in `build/`. |

Both modes launch the temporary test host through LaunchServices.
The host must print `VerilogIDE regression complete`. A missing marker,
launch failure or 180-second host timeout fails the run. The timeout covers
only the running probe, excluding Xcode and Swift compilation. CI streams
progress so a stalled step can be identified. Apple Silicon is the default
runner. The manual workflow also supports Intel.

The Settings checks supply temporary preferences to the regression app.
They compare two new terminals with different shells and measure the
1,000 and 2,000 line scrollback limits. A two-top simulation checks
compiler path reset, plusargs, the output folder, save-before-run, native
Trace and automatic Problems display using a deliberate syntax error.
The dialog tests use a visible host window and print each expected
title and button before the corresponding action. If a run stops there,
check the reported run-loop mode, activation, modal window and visibility.
The harness waits for the expected visible panel and checks its contents
before clicking. In CI, an editor probe still running after 90 seconds
also attempts to print a short stack sample of its own process. The
180-second deadline and completion marker still apply.

The native suites overlap. Record their individual counts, warnings and exits.
A successful CI editor run does not cover the full terminal or GTKWave probes.

## Manual checks

1. Copy the [counter exercise](Samples/Exercises/counter) outside the checkout.
   Open its folder and testbench. Search for `enable` with ⇧⌘F and choose a
   result. Try ⇧⌘P, Down and Escape. Check focus and cursor position.
2. In Settings → Simulation select the counter, set `+SEED=42` in Runtime,
   save and check the defaults remain independent. Enable native Trace in
   Behavior. This example does not consume the seed. Core tests exercise a
   testbench that reads plusargs.
3. Press ⌘R and verify `PASS counter` and ten declarations in the supplied
   example with Icarus 13. Inspect reset at zero, move to 30 ns and check q
   is 2. Zoom and Fit, then repeat after a failing edit. Follow Problems to
   source and restore the example before continuing.
4. Test a second project during simulation. Verify the correct project owns
   the console, history and VCD. Check [GTKWave behavior](docs/waveform-viewer.md).
5. Try ⌘T, ⌘D and ⇧⌘D. Resize both dividers. Quit and relaunch with saved
   files and compare the selected tab, location, layout and settings.
6. Follow the [release checklist](docs/RELEASE.md) for independent clean
   installation, permissions, accessibility, real keyboard and recovery
   acceptance. For the measured results see [report.md](report.md).
