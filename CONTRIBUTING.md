# Contributing to VerilogIDE

VerilogIDE targets local Verilog and SystemVerilog simulation on macOS. Small
reproducible bug reports are especially useful during development. The project is
[MIT-licensed](LICENSE). Please discuss proposed contributions in an issue
before sending code. By submitting original contributions for inclusion you
agree to their distribution under MIT; share only material you have permission
to publish. Identify third-party material and its license, retain all required
notices, and update [third-party notices](THIRD_PARTY_NOTICES.md) for dependencies.

## Try the editor

Follow the [first simulation](README.md#first-simulation) in a fresh checkout.
Use disposable projects when testing save, recovery, file operations or Clean.
Record the commit with `git rev-parse --short HEAD` and note your macOS, Xcode
and Icarus versions. For a typing issue, include the keyboard layout and whether
it happens on typing, paste or both. Use the
[bug form](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new?template=bug.yml)
for ordinary defects. See [SECURITY.md](SECURITY.md) for sensitive reports.

## Documentation changes

Start at the [documentation home](docs/index.md) and update relevant guides
when a visible command, menu, option or output changes. Verify relative
links/anchors, use checked fixtures, note the tested revision, and mark
unverified manual steps. Do not label earlier screenshots as current or
share screenshots of private designs. See the [developer guide](docs/developer-guide.md).

## Before proposing a change

1. Branch from current main. Keep the diff focused on one problem.
2. Keep simulation and parsing logic in `Packages/VerilogIDECore` and macOS UI
   in `VerilogIDE`. Add a failing case for the behavior you are fixing.
3. Run the relevant checks below. Report the command, outcome and any checks
   you could not run. Describe manual UI checks separately.
4. Review `git diff --check` and inspect staged paths. Exclude private RTL,
   credentials, personal paths, captures containing private data, editor state,
   build products, waveform files and generated history.

| Check | Command |
| --- | --- |
| Swift core on macOS | `swift test --package-path Packages/VerilogIDECore` |
| Eleven temporary Icarus checks | `Scripts/verify_samples.sh` |
| Core, samples, Debug build and native editor | `Scripts/test_all.sh` |
| Terminal and workspace after Debug | `Scripts/verify_terminal.sh` |
| Ad-hoc signed local Release build | `Scripts/build_app.sh` |

To verify quote handling, enable macOS smart quotes, open a disposable HDL file
and **type** `$display("ok");`, `8'hFF` and `1'b0`. Save, reopen and confirm
straight ASCII punctuation. Switch tabs and repeat. Check Undo and Redo and
paste a comment containing curly quotes. The comment should stay unchanged.
