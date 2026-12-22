#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: full verification requires macOS and Xcode." >&2
  exit 2
fi
for tool in swift xcodebuild iverilog vvp; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: missing $tool" >&2; exit 2; }
done
sw_vers
xcodebuild -version
swift --version
iverilog -V
vvp -V
swift test --package-path Packages/VerilogIDECore
Scripts/verify_samples.sh

xcodebuild -project VerilogIDE.xcodeproj -scheme VerilogIDE \
  -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath "$ROOT/build/VerificationDerivedData" CODE_SIGNING_ALLOWED=NO build

# Exercise the real SwiftUI/AppKit source editor without launching a shell.
Scripts/verify_terminal.sh "$ROOT/build/VerificationDerivedData" --editor-only
