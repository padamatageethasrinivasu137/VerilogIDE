# Security and privacy

VerilogIDE is under development. Please identify the affected commit in your
report. There is no supported stable release yet.

## Reporting a sensitive problem

Use **Security → Report a vulnerability** on the
[repository security page](https://github.com/padamatageethasrinivasu137/VerilogIDE/security)
if available. If the button is unavailable, open a public issue asking the
maintainer to arrange a private channel. Omit the details until a private
channel is available. Do not post confidential code or sensitive logs.

In private, include the revision, macOS version, affected feature, observed
impact and a minimal reproduction using disposable files. Remove credentials,
private paths, shell history and proprietary designs.

## Running projects

The IDE launches local tools and a shell with your account's permissions.
Review unfamiliar HDL, includes, simulation inputs and tool settings before
running anything. A temporary simulation directory does not isolate a program
from your files. Keep important projects backed up. Review each path shown by
Clean before confirming permanent removal, particularly for legacy files.
