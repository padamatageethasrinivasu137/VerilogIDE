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
swiftc -parse-as-library -swift-version 5 -module-cache-path "$derived/ModuleCache.noindex" \
  -I "$products" "$products/SwiftTerm.o" "$products/VerilogIDECore.o" \
  "${sources[@]}" Scripts/TerminalRegression.swift Scripts/WorkspaceRegression.swift Scripts/EditorRegression.swift -o "$scratch/probe"
mkdir "$scratch/home" "$scratch/second"
HOME="$scratch/home" ZDOTDIR="$scratch/home" HISTFILE=/dev/null \
  PYTHON_HISTORY=/dev/null "$scratch/probe" "$scratch" "${@:2}"
