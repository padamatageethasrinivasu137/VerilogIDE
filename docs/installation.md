# Installation

[Documentation home](index.md) · [Next — create a project](first-project.md)

## Requirements

- A Mac running macOS 14 or later (the project's configured deployment target).
- Use full Xcode. The 1.1 local checks used an Apple Silicon Mac with macOS
  27.2.1, Xcode 27.3, Swift 6.4.4 and Icarus 13.0. Xcode 15.3 is the
  documented baseline. The oldest macOS and Xcode pairing is unverified.
- Git and Icarus Verilog (`iverilog` compiler and `vvp` runtime).
- Internet access for initial Xcode package resolution and tool installation.
- GTKWave is optional. Signals → Trace displays a native VCD preview.

There is no signed, notarized stable installer yet. Linux runs sample checks
but does not run the macOS app; Windows is not a supported app platform.

## 1. Prepare Xcode and the simulation tools

Install full Xcode from Apple, open it once, and complete any first-launch
setup. In macOS Terminal, check:

```sh
xcodebuild -version
swift --version
git --version
```

If Xcode is installed but the commands point to Command Line Tools only,
select the intended full Xcode in Xcode Settings > Locations, Command Line
Tools, and retry. If you use Homebrew, follow its official
[installation instructions](https://brew.sh/) if it is not installed.
Then run:

```sh
brew install icarus-verilog
iverilog -V
vvp -V
command -v iverilog
command -v vvp
```

To add GTKWave, use an available macOS build from its
[project](https://gtkwave.github.io/gtkwave/) or a trusted package source.
Availability depends on the Mac and macOS version; a specific GTKWave
Homebrew formula is not assumed.

## 2. Get and build the app

Choose a parent directory where you want to keep the application source
(e.g. your home directory), then run:

```sh
cd ~
git clone https://github.com/padamatageethasrinivasu137/VerilogIDE.git
cd VerilogIDE
open VerilogIDE.xcodeproj
```

In Xcode, select the VerilogIDE scheme and My Mac destination, then Run
(Command-R in Xcode). Allow Xcode to resolve SwiftTerm before building.
For an ad-hoc signed local Release build, from the repository root:

```sh
Scripts/build_app.sh
open build/VerilogIDE.app
```

The script builds locally and copies the bundle to `build/VerilogIDE.app`;
it does not install into Applications. If you cannot launch a locally
built app, diagnose the Xcode error or macOS security message instead of
disabling system-wide security. See [troubleshooting](troubleshooting.md).

Verify the local signature with `codesign --verify --deep --strict build/VerilogIDE.app`.
The build script checks both license files and leaves Applications unchanged.
Ad-hoc signing does not provide Developer ID or notarization.

## 3. Verify tools inside VerilogIDE

Choose Build > Toolchain Manager, then Detect Tools. If Icarus tools are
missing, use Settings > Tools to enter the executable paths printed by
`command -v` above. GTKWave can be selected separately. The Tools tab or
Toolchain Manager can refresh tool detection.

## Install in Applications

For a first install, run the [AND gate check](first-project.md), quit the
app, then in Finder choose **Go → Go to Folder** and enter the path to your
checkout's `build` directory. Drag `VerilogIDE.app` to Applications if there
is no existing copy. Open the copy in Applications and check **VerilogIDE →
About VerilogIDE** for version 1.1. The app needs the external tools to
remain installed. Your HDL projects can live anywhere you can read and write.

If a copy already exists, follow the update steps below before replacing it.

## 4. Update or roll back

Save work, close the app and keep your HDL projects outside the source checkout.
From the checkout root:

```sh
git status --short --branch
git rev-parse --short HEAD
```

If the checkout is clean and you are on main, run
`git pull --ff-only origin main`, then rebuild. If it is dirty, stop and
preserve your changes before updating. If a new build fails, retain the last
working app or open a separate checkout at its known-good commit. Do not use
a destructive Git reset to fix a build. Review the [release checklist](RELEASE.md)
for candidate install/update checks.

For a local installation, first test the built app on a copy of a sample.
Quit VerilogIDE and archive the old app outside Applications. Check that
the archive extracts correctly before replacing the app. Recheck the
signature and launch the installed path explicitly. If a smoke test fails,
quit and restore the verified archive. Preserve preferences and recovery data.

No purchase or license key is required for VerilogIDE. Third-party tools
have their own licenses; see [third-party notices](../THIRD_PARTY_NOTICES.md).
