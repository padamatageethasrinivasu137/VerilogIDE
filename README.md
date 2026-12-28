# VerilogIDE 1.1

[![macOS and Linux verification](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/workflows/macos-verify.yml/badge.svg?branch=main)](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/workflows/macos-verify.yml)

**Write RTL, run a testbench and inspect waveforms in one native Mac app.**
VerilogIDE connects a SwiftUI and AppKit editor to Icarus Verilog, a terminal,
clickable diagnostics and a built-in VCD viewer. Start with an AND gate or
open an existing project with several modules.

[Install](docs/installation.md) · [First project](docs/first-project.md) · [Examples](Samples/Exercises/README.md) · [User guide](docs/index.md) · [Troubleshooting](docs/troubleshooting.md)

![A multiplexer testbench above its clock, select, input bus and output traces](docs/sample-trace.png)

*Signals → Trace in the [multiplexer walkthrough](docs/quick-start.md). GTKWave is optional.*

## Before you start

| You need | Why |
| --- | --- |
| macOS 14 or newer | The desktop app runs on macOS. Linux can run the standalone HDL examples. |
| Full Xcode, Git and an internet connection for the first build | Xcode resolves the pinned [SwiftTerm dependency](THIRD_PARTY_NOTICES.md). Use a recent Xcode compatible with your Mac. |
| Icarus Verilog, including `iverilog` and `vvp` | The compiler builds your design and testbench. The runtime executes the simulation. |

Version 1.1 is available as **source**. Build locally using the steps below.
There is no notarized installer. See [tested versions and limits](docs/installation.md)
and [changes in 1.1](CHANGELOG.md). SystemVerilog support depends on Icarus.
The supported workflow covers RTL simulation and debugging. Synthesis, FPGA
programming, physical implementation and full UVM support are outside its scope.

## Quick start

Open Xcode once to finish setup. In Terminal, install Icarus with
[Homebrew](https://brew.sh/) if needed. Skip the first line if both tools
are already installed.

```sh
brew install icarus-verilog
command -v iverilog
command -v vvp
git clone https://github.com/padamatageethasrinivasu137/VerilogIDE.git
cd VerilogIDE
Scripts/build_app.sh
open build/VerilogIDE.app
```

The build script creates a locally signed app in the checkout. To work in
Xcode, open `VerilogIDE.xcodeproj`, choose **VerilogIDE → My Mac**, then press
**⌘R**. See [installation and updates](docs/installation.md) for tool paths,
copying the app to Applications and rollback.

## First simulation

1. In VerilogIDE, check **Settings → Tools** for Icarus and VVP. For a native-only first run, turn off automatic GTKWave launch in **Simulation → Behavior**.
2. Choose **File → New Project**, name it `gate_lab`, choose **SystemVerilog** and select a location outside this checkout. Click **Create**.
3. With `gate_lab.sv` active, press **⌘R** in VerilogIDE. The generated testbench drives all four input combinations. Look for `PASS: all four input combinations` in **Simulation**.
4. Open **Signals → Trace**, choose **Fit** and inspect `a`, `b` and `y`. The output should be high only during the final 10 ns.

[Try a deliberate error and repair it](docs/first-project.md) or [open the counter](Samples/Exercises/README.md)
to see reset, wraparound and hold. Already have RTL? **⇧⌘O** opens the
project folder. Start from its testbench and [configure the top module,
source order and include paths](docs/simulation.md).

Only run trusted projects. Simulators and integrated shells run with your
account's permissions. Keep backups and read the [security guide](SECURITY.md).

## Editing HDL

The source editor disables macOS smart quotes, automatic dash conversion,
text replacements and spelling corrections. Type straight quotes in HDL
literals and strings. Existing files and pasted Unicode stay intact. Retype
any curly quotes that already broke a literal.

```verilog
module quote_check;
    reg [7:0] a;
    reg sel;
    initial begin
        a = 8'hFF;
        sel = 1'b0;
        $display("a=%h sel=%b", a, sel);
    end
endmodule
```

| Action | Shortcut |
| --- | --- |
| Show completions | Control-Space |
| Go to module definition | F12 or ⌥⌘G |
| Go to line | ⌥⌘L |
| Find in Files | ⇧⌘F |
| Show or hide Explorer | ⌘B |
| Open command palette | ⇧⌘P |
| New terminal | ⌘T |
| Stop simulation | ⌘. |
| Show or hide the bottom panel | ⌘J |

## Help improve VerilogIDE

Try the [student testing guide](docs/TRY_IT.md), [report a bug](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=bug.yml)
or [suggest a feature](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=feature.yml).
See [contributing](CONTRIBUTING.md) for focused checks and [release preparation](docs/RELEASE.md)
for the remaining review steps. FPGA workflows are outside the current scope.

## Documentation

[Changes](CHANGELOG.md) · [Progress](PROGRESS.md) · [Verification](TESTING.md)

| For users | For contributors |
| --- | --- |
| [Workspace and editor](docs/user-guide.md) | [Developer guide](docs/developer-guide.md) |
| [Project management](docs/project-management.md) | [Contribution guide](CONTRIBUTING.md) |
| [Simulation](docs/simulation.md) and [waveforms](docs/waveform-viewer.md) | [Release checklist](docs/RELEASE.md) |
| [Settings](docs/settings.md) and [keyboard shortcuts](docs/keyboard-shortcuts.md) | [Security](SECURITY.md) |
| [Troubleshooting](docs/troubleshooting.md) and [FAQ](docs/faq.md) | [Third-party notices](THIRD_PARTY_NOTICES.md) |

## Tests

Run `Scripts/verify_samples.sh` with Icarus for eleven isolated checks.
On a Mac with Xcode, run `Scripts/test_all.sh` for the Swift core, samples,
Debug build and native editor and workspace probes. See [testing](TESTING.md)
for interactive terminal and GTKWave checks and the [developer guide](docs/developer-guide.md)
for the source map and editor diagnostics.

## Updating a Git checkout

Save work, quit the app and run `git status --short --branch`. On a clean
`main`, use `git pull --ff-only origin main` and rebuild. Test the new app
before replacing an existing installation. Keep your HDL projects outside
the checkout. [Update and rollback instructions](docs/installation.md#4-update-or-roll-back).

## License

VerilogIDE is free and open source. Original code is covered by the
[MIT License](LICENSE), Copyright (c) 2026 Padamata Geetha Srinivasu.
Third-party software retains its own terms. See [third-party notices](THIRD_PARTY_NOTICES.md).
