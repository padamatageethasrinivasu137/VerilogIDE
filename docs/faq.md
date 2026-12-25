# Frequently asked questions

[Documentation home](index.md)

**Is VerilogIDE free?** Yes. The official project is intended to stay free and
the owner's original code uses the [MIT license](../LICENSE). Downstream users
may also modify or commercially redistribute it under MIT's terms. Other
tools keep their own [licenses](../THIRD_PARTY_NOTICES.md).

**Can I install it on Windows or Linux?** The native SwiftUI/AppKit app targets
macOS. The independent Icarus sample checks also run on Linux, but that is
not support for running the app there.

**Do I need physical hardware?** No; simulations run on your Mac with Icarus.
The current supported development scope is simulation and waveform inspection.
FPGA, board programming and synthesis are not supported release workflows,
even though legacy implementation files remain in the source tree.

**Does it support SystemVerilog?** It offers Icarus language modes including
SystemVerilog 2012. The actual language feature set depends on the installed
Icarus version. Editor completion/indexing is not a full compiler.

**Do I need GTKWave?** No for compilation or text logs. GTKWave is required
for the external graphical waveform workflow. Signals lists available
declarations for selection and order; it is not a native waveform plot.

**Can I open an existing HDL project?** Yes, open the enclosing folder and
configure dependencies/top as needed. A conventional source/testbench
layout helps discovery. Keep important projects backed up.

**Does a successful run mean my design works?** Not by itself. Test expected
values or assertions, including edge cases. The example fixture verification
checks runs and output structure, not complete correctness of arbitrary RTL.

**Where is the stable download?** There is no stable signed/notarized release
yet. Build from source using [installation](installation.md).

**How can I help?** Try the [student exercise](TRY_IT.md), report interesting
failures with reproducible steps, improve explanations or read the
[contribution guide](../CONTRIBUTING.md).
