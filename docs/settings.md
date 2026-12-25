# Settings reference

[Documentation home](index.md) · [Simulation](simulation.md)

Click Settings in the toolbar or open the macOS app settings. These
preferences are stored locally; do not assume your project overrides travel
with a copied HDL folder.

| Tab | Setting | Purpose |
| --- | --- | --- |
| General | Theme | System, Light or Dark |
| General | Default project directory | Initial location for newly created projects |
| General | Save all files before running a simulation | Initially on; failed saves prevent the run |
| General | Open GTKWave automatically after a successful simulation | Initially on; turn off if you want to inspect logs first |
| Editor | Editor font | Blank uses SF Mono preference/fallback |
| Editor | Font size | Settings stepper 9–28 pt; editor zoom keys also exist |
| Editor | Wrap editor lines | Initially on |
| Terminal | Monospaced font | System or available fixed-pitch font |
| Terminal | Font size | 9–28 pt |
| Tools | iverilog, vvp, GTKWave paths | Override executable detection; detect tools or open manager |

## Simulation

Check the path displayed at the top. With a project open, click Save for
Project after edits; Use Defaults clears its override. With no project open,
Save Defaults changes fallback preferences.

| Field | Default for fresh settings | Example or explanation |
| --- | --- | --- |
| Language | SystemVerilog 2012 | Also supports SystemVerilog 2009, Verilog 2005 and 2001 modes through Icarus |
| Top module | Blank | Automatic detection; `mux2_tb` to choose explicitly |
| Ordered sources | Blank | Automatic dependencies; `src/mux/mux2.v testbench/mux2_tb.v` for the MUX |
| Include directories | Blank | `include "shared headers"` for two directory entries |
| Defines | Blank | `DEBUG WIDTH=8` passes two preprocessor definitions |
| Compiler flags | Blank | `-Wall` to request warnings |
| Waveform directory | `simulation` | Choose the output directory deliberately |
| Timeout | 60 seconds | UI allows 5–3600 seconds in 5-second steps |
| Keep only the latest 10 verified compiler builds | Off | Project-only, opt-in retention; not a general storage cap |

Quote paths with spaces; entries are tokenized without shell expansion.
Use trusted flags and paths. Previous installations may inherit older
defaults; review each field rather than assuming the table values.
SystemVerilog features are limited by the installed Icarus compiler, and
the source index does not implement all HDL semantics.

## Toolchain Manager

Build > Toolchain Manager lists tool status and paths, Detect Tools attempts
discovery, Refresh refreshes statuses and Choose selects an installed tool.
If an Install option appears, review its action before agreeing. No FPGA
tool installation is needed for the supported simulation workflow.
See [installation](installation.md) for setup and [troubleshooting](troubleshooting.md)
for missing tools.
