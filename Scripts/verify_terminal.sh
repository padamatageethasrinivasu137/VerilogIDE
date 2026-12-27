#!/bin/bash
# Run against the production host and the exact package objects built by Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
derived="${1:-build/VerificationDerivedData}"
products="$derived/Build/Products/Debug"
objects="$derived/Build/Intermediates.noindex/VerilogIDE.build/Debug/VerilogIDE.build/Objects-normal/$(uname -m)"
if [[ ! -r "$objects/VerilogIDE.SwiftFileList" ]]; then
  echo "Build the native Debug scheme with Scripts/test_all.sh first." >&2
  exit 2
fi
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vide-terminal.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
sources=()
while IFS= read -r file; do
  [[ "$file" == */VerilogIDEApp.swift ]] || sources+=("$file")
done < "$objects/VerilogIDE.SwiftFileList"
# Give the AppKit test host a stable identity. A bare command-line
# executable can be visible without being eligible for foreground focus.
bundle="$scratch/VerilogIDE Regression.app"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.local.VerilogIDE.Regression</string>
  <key>CFBundleExecutable</key><string>probe</string>
  <key>CFBundleName</key><string>VerilogIDE Regression</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
swiftc -parse-as-library -swift-version 5 -module-cache-path "$derived/ModuleCache.noindex" \
  -I "$products" "$products/SwiftTerm.o" "$products/VerilogIDECore.o" \
  "${sources[@]}" Scripts/TerminalRegression.swift Scripts/WorkspaceRegression.swift Scripts/EditorRegression.swift Scripts/IntegrationRegression.swift -o "$bundle/Contents/MacOS/probe"
mkdir "$scratch/home" "$scratch/second"
if [[ "${2:-}" == --editor-only ]]; then
  HOME="$scratch/home" ZDOTDIR="$scratch/home" HISTFILE=/dev/null \
    PYTHON_HISTORY=/dev/null "$bundle/Contents/MacOS/probe" "$scratch" "${@:2}"
else
  # LaunchServices supplies the normal foreground activation handshake.
  # open -W reports launch, not the child's exit status. Require an explicit
  # completion marker too, so a crash or test failure cannot look successful.
  codesign --force --sign - "$bundle"
  /usr/bin/open -n -W --stdout "$scratch/checks" --stderr "$scratch/errors" \
    --env "HOME=$scratch/home" --env "ZDOTDIR=$scratch/home" --env HISTFILE=/dev/null \
    --env PYTHON_HISTORY=/dev/null --env "VERIFY_GTKWAVE=${VERIFY_GTKWAVE:-0}" \
    --env "PATH=$PATH" "$bundle" --args "$scratch" "${@:2}"
  cat "$scratch/checks"
  cat "$scratch/errors" >&2
  grep -qx 'VerilogIDE regression complete' "$scratch/checks"
fi
