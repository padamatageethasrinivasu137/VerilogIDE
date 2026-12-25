# Troubleshooting

[Documentation home](index.md) · [Installation](installation.md)

Work on a copy of your project. Preserve unsaved files and the last working
build. In Terminal, record the app's checkout commit with
`git rev-parse --short HEAD` and the tool versions with
`sw_vers`, `xcodebuild -version`, `iverilog -V` and `vvp -V`.

## Installation and tools

| Symptom | Check or next step |
| --- | --- |
| Xcode build fails | Confirm full Xcode is selected, scheme VerilogIDE and destination My Mac; inspect the first real compiler/package error. |
| SwiftTerm cannot resolve | Check network/package resolution in Xcode and retry. Preserve the pinned dependency; do not substitute unknown source. |
| Icarus not found | Run `command -v iverilog` and `command -v vvp`; install if absent and enter paths in Settings > Tools. |
| GTKWave unavailable | Install a compatible macOS viewer separately or disable auto-launch and use Simulation/Signals. |
| Local unsigned build cannot launch | Check Xcode build and exact macOS message. Do not switch off Gatekeeper or other system protections globally. |

See the [installation guide](installation.md) for the supported source build.

## Simulation

| Symptom | What to try |
| --- | --- |
| No active Verilog file | Select a .v or .sv editor tab, not a README/header. |
| No testbench detected | Open the enclosing project with source and testbench; name the testbench conventionally (e.g. `mux2_tb`), review the actual module name and active project settings. Use the template if needed. |
| Wrong / ambiguous testbench | Select the precise candidate; set a unique Top module in Settings if needed. |
| Unknown module type | Match the instantiated module name exactly to its declaration; verify dependencies or explicit Ordered sources including the testbench. |
| Syntax error | Select a Problems row with a location. Check semicolons, paired blocks, straight quotes and the selected HDL standard. |
| Unexpected old code | Save the editor; when auto-save is off the simulator reads disk, not unsaved buffers. |
| Run times out or never finishes | Add a defined stop condition / `$finish` to the testbench; check delays and clock generation, then use Stop. Do not simply increase timeout for an unintended infinite loop. |
| File input missing at runtime | Check relative paths against the fresh runtime directory described in the [simulation guide](simulation.md#output-and-runtime-files). |

To distinguish simulator problems from the app, run `Scripts/verify_samples.sh`
from the checkout root. This executes isolated fixtures, not your personal
project. The fixture suite includes expected negative tests that are
reported as PASS when the expected failure is correctly observed.

## Waveforms

| Symptom | What to try |
| --- | --- |
| No waveform | Check for a successful run and `$dumpfile` / `$dumpvars` in the testbench; choose the generated wrapper if applicable. |
| Previous waveform label | The last run did not replace the old waveform. Read the current simulation output; check the actual new file path. |
| GTKWave shows old transitions | Try its Reload Waveform command; compare the time range, signal list and VCD filename with the latest run. |
| Unexpected output filename | An existing file could not be verified as an IDE-owned artifact; look for a run-specific VCD. Do not manually delete unknown files just to force the common name. |
| Unknown (x) value | Initialize stimulus, check the reset and clock, widths, connections and driving logic; an undriven/uninitialized signal may be unknown. |

## Editor, Explorer and recovery

- Curly quotes already present in HDL: retype straight quotes; save and reopen.
  The editor does not rewrite existing Unicode automatically.
- Blank editor or missing text: keep your changes, reopen a small copied
  fixture and note whether line numbers/text are visible. The developer's
  Diagnostics > Editor Rendering Lab can help isolate rendering.
- Shortcut does not respond: focus the required editor/Explorer/terminal
  pane and try its menu item. Report the keyboard layout and focus.
- Rename or refresh seems wrong: check Finder and open tabs; do not repeat
  a destructive operation blindly.
- Disk conflict or missing unsaved edits: use File Operations > Recover
  Unsaved Documents and save recovered text to a separate file before
  replacing anything.
- **Files remain after Clean.** Clean Build intentionally keeps waveforms.
  Clean Waveforms and Clean All Generated Files require matching local run
  records. A timestamped name alone cannot prove ownership. Close GTKWave,
  stop other simulations and choose **Build → Advanced Cleanup…** for older
  artifacts or supported external binaries. Select only disposable files,
  review exact paths and sizes, then confirm or cancel. Source files, scripts,
  saved layouts, recovery data, open documents, unknown files and external
  debug bundles remain protected. Empty build containers are removed only
  when safe; hidden or late-arriving files prevent deletion.

## Report a problem

Open the [bug form](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=bug.yml).
Give the commit, hardware/OS/Xcode/Icarus versions, exact steps, expected
and actual result, and a small reproducible example. Crop screenshots and
remove private paths, RTL, keys, history and credentials from logs.
For security issues use the private route in [SECURITY.md](../SECURITY.md).
