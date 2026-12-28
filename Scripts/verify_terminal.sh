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
bundle="$scratch/VerilogIDE Regression.app"
cleanup_regression_host() {
  # LaunchServices may retain entries for deleted test hosts. Unregister
  # only this run's temporary bundle while it still exists.
  local registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  if [[ -x "$registry" && -d "$bundle" ]]; then
    "$registry" -u "$bundle" >/dev/null 2>&1 || true
  fi
  rm -rf "$scratch"
}
trap cleanup_regression_host EXIT
sources=()
while IFS= read -r file; do
  [[ "$file" == */VerilogIDEApp.swift ]] || sources+=("$file")
done < "$objects/VerilogIDE.SwiftFileList"
# Give the AppKit test host a stable identity. A bare command-line
# executable can be visible without being eligible for foreground focus.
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
# LaunchServices gives AppKit a foreground session for both test modes.
# Keep the host out of the Desktop checkout. Foundation may block obtaining
# a protected working directory while launching a subprocess. Copy HDL only.
if [[ "${2:-}" == --editor-only ]]; then
  for file in Samples/Exercises/*/{src,testbench}/*.sv \
    Samples/mux2_demo/src/mux/mux2.v Samples/mux2_demo/testbench/mux2_tb.v; do
    mkdir -p "$scratch/fixtures/$(dirname "$file")"
    cp "$file" "$scratch/fixtures/$file"
  done
fi
codesign --force --sign - "$bundle"
touch "$scratch/checks" "$scratch/errors"
stream=""
if [[ "${CI:-}" == true ]]; then
  tail -n +1 -f "$scratch/checks" &
  stream=$!
fi
result=0
/usr/bin/open -n -W --stdout "$scratch/checks" --stderr "$scratch/errors" \
  --env "HOME=$scratch/home" --env "ZDOTDIR=$scratch/home" --env HISTFILE=/dev/null \
  --env PYTHON_HISTORY=/dev/null --env "VERIFY_GTKWAVE=${VERIFY_GTKWAVE:-0}" \
  --env "CI=${CI:-false}" \
  --env "CAPTURE_SAMPLE=${CAPTURE_SAMPLE:-0}" \
  --env "PATH=$PATH" "$bundle" --args "$scratch" "${@:2}" || result=$?
if [[ -n "$stream" ]]; then
  # Let tail finish its last read before removing the private files.
  sleep 2
  kill "$stream" 2>/dev/null || true
  wait "$stream" 2>/dev/null || true
else
  cat "$scratch/checks"
fi
cat "$scratch/errors" >&2
# open reports launch, not the child's exit status. A crash, timeout or
# early return must fail the run even if the application launched.
[[ "$result" == 0 ]]
grep -qx 'VerilogIDE regression complete' "$scratch/checks"
if [[ "${2:-}" == --editor-only && "${CAPTURE_SAMPLE:-0}" == 1 ]]; then
  mkdir -p build
  cp "$scratch/fixtures/build/"*.png build/
fi
