#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PROJECT="VerilogIDE.xcodeproj"
SCHEME="VerilogIDE"
DERIVED="$ROOT/build/VerificationDerivedData"

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -disableAutomaticPackageResolution \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_SOURCE="$DERIVED/Build/Products/Release/VerilogIDE.app"
APP_DEST="$ROOT/build/VerilogIDE.app"
# Samples can contain private histories and locally generated simulation outputs.
# Use the checkout's source examples, never embed the working tree in the app.
if [[ -e "$APP_SOURCE/Contents/Resources/Samples" ]]; then
  echo "Unexpected sample workspace in app resources. Clean the Xcode build product and rebuild." >&2
  exit 1
fi
# Check license resources before replacing the existing output bundle.
cmp "$ROOT/LICENSE" "$APP_SOURCE/Contents/Resources/LICENSE"
cmp "$ROOT/VerilogIDE/Resources/LICENSE-SwiftTerm.txt" "$APP_SOURCE/Contents/Resources/LICENSE-SwiftTerm.txt"
# Xcode merges the file types with the generated bundle metadata. A missing
# declaration breaks Open With from sandboxed macOS apps.
for key in CFBundleDocumentTypes UTImportedTypeDeclarations; do
  declared="$(plutil -extract "$key" xml1 -o - "$ROOT/VerilogIDE/Resources/Info.plist")"
  packaged="$(plutil -extract "$key" xml1 -o - "$APP_SOURCE/Contents/Info.plist")"
  if [[ -z "$declared" || "$declared" != "$packaged" ]]; then
    echo "Release bundle is missing the expected $key." >&2
    exit 1
  fi
done
mkdir -p "$ROOT/build"
stage="$(mktemp -d "$ROOT/build/stage.XXXXXX")"
ditto "$APP_SOURCE" "$stage/VerilogIDE.app"
codesign --force --sign - "$stage/VerilogIDE.app"
codesign --verify --strict --deep "$stage/VerilogIDE.app"
# Only replace the previously generated local output. Never touch /Applications.
if [[ -e "$APP_DEST" ]]; then
  [[ ! -L "$APP_DEST" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_DEST/Contents/Info.plist")" == dev.local.VerilogIDE ]]
  mv "$APP_DEST" "$stage/previous.app"
fi
if ! mv "$stage/VerilogIDE.app" "$APP_DEST"; then
  if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$APP_DEST"; fi
  exit 1
fi
if [[ -d "$stage/previous.app" ]]; then rm -rf "$stage/previous.app"; fi
rmdir "$stage"
echo "Built: $APP_DEST"
