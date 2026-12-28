# Third-party notices and license audit

VerilogIDE's original code and documentation are licensed under the [MIT License](LICENSE).
Third-party materials retain their respective rights and terms. This file is an inventory,
not a replacement for upstream license texts.

## Linked library and package resolution

| Component | License | Use and notice |
| --- | --- | --- |
| [SwiftTerm v1.10.1](https://github.com/migueldeicaza/SwiftTerm/tree/5c83a9d214e7354697624c11deb4e488bdcfabad) | MIT | Linked library; pinned at `5c83a9d214e7354697624c11deb4e488bdcfabad`. The [complete notice](VerilogIDE/Resources/LICENSE-SwiftTerm.txt) matches the [upstream license](https://github.com/migueldeicaza/SwiftTerm/blob/5c83a9d214e7354697624c11deb4e488bdcfabad/LICENSE) and is already an app resource. It includes the Miguel de Icaza, xterm.js, SourceLair and Christopher Jeffrey notices. |
| [Swift Argument Parser](https://github.com/apple/swift-argument-parser/blob/main/LICENSE.txt) | Apache-2.0 with Swift Runtime Library Exception | Declared by SwiftTerm's [pinned package manifest](https://github.com/migueldeicaza/SwiftTerm/blob/5c83a9d214e7354697624c11deb4e488bdcfabad/Package.swift) from version 1.0.0; used by its separate Termcast executable, not the SwiftTerm library target. May be resolved/downloaded by SwiftPM. VerilogIDE selects only SwiftTerm's library product. The Xcode [resolution file](VerilogIDE.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) records version 1.8.2. |
| VerilogIDECore | Project MIT | Local package, owned project code. No externally declared package dependencies. |

Apple macOS frameworks (including SwiftUI and AppKit), SDK, system utilities and
system symbols remain subject to Apple's and their respective providers' terms.
Nothing here grants rights to redistribute Apple's SDK or OS components.

## Separately installed tools

These are not vendored or linked into VerilogIDE. It runs external programs
and exchanges files, standard streams or command arguments. The current build
configuration does not package their executables. Install them independently;
their own licenses apply. The following upstream licenses are an overview, not
a claim about all versions, optional libraries or platform packages.

| Tool | Upstream terms / source |
| --- | --- |
| Icarus Verilog (`iverilog`, `vvp`) | [GPL v2 or later for main compiler code](https://github.com/steveicarus/iverilog/blob/master/main.cc); [COPYING](https://github.com/steveicarus/iverilog/blob/master/COPYING). |
| GTKWave (optional viewer) | [GPL v2 license text](https://github.com/gtkwave/gtkwave/blob/master/LICENSE); other component terms may apply. |
| Homebrew | [BSD-2-Clause](https://github.com/Homebrew/brew/blob/master/LICENSE.txt). |
| Yosys, nextpnr-xilinx (retained FPGA code, outside v1 scope) | [Yosys ISC](https://github.com/YosysHQ/yosys), [nextpnr-xilinx ISC](https://github.com/gatecat/nextpnr-xilinx); dependencies and device data may have separate terms. |
| openFPGALoader, Verilator (retained tooling) | [openFPGALoader Apache-2.0](https://github.com/trabucayre/openFPGALoader/blob/master/LICENSE), [Verilator LGPL-3.0 license text](https://github.com/verilator/verilator/blob/master/LICENSE); inspect exact releases and component alternatives before redistribution. |
| AMD Vivado | Separately licensed proprietary tool; no distribution rights granted by VerilogIDE. |
| SSH, rsync and shell | Separately supplied by the operating system or user; use their installed version's terms. |

CI uses [actions/checkout v4](https://github.com/actions/checkout/blob/v4/LICENSE)
and [actions/upload-artifact v4](https://github.com/actions/upload-artifact/blob/v4/LICENSE)
(both MIT); these run in CI and are not application dependencies.

## Audit record — 2026-12-25

- Audited public main at `1429e24eab9c1eb455aca1b4e4429e0999e2d4f2`.
  The complete recursive tree contained 95 files: 94 text files inspected for
  dependency references, attribution and license markers, plus one PNG
  (`docs/sample-workspace.png`). Session 038 in [report.md](report.md) documents
  that image as the native app's CI-generated sample capture; system UI and
  symbols depicted in it are not relicensed. No vendored dependency source,
  submodule, app bundle or external executable was found in the current tree.
- Reviewed the Xcode package/product references, local Swift package manifest,
  resource phase, build scripts, workflow and tool locator. The complete
  SwiftTerm notice matched upstream at the exact revision. All 58 commits
  returned for main were associated with the repository owner's GitHub account.
- No identified dependency incompatibility blocks applying MIT to the owner's
  original code. Owner authorized that license and intends official VerilogIDE
  to remain free and open source; MIT still permits downstream commercial use.
  This is a repository-level review, not proof of independent authorship of
  every line or license clearance for removed historical or untracked files.
- Actual binary distribution remains a separate gate: inspect resolved package
  versions, linked libraries and resources, compare license files in the built
  app, check all bundled items/third-party notices, and review signing and
  notarization. Re-audit before bundling external tools, importing board data,
  upgrading dependencies, adding assets or changing the linked product set.
