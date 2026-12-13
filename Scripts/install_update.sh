#!/bin/bash
set -euo pipefail

# Overlay this verified source tree onto an existing VerilogIDE checkout.
# The target is backed up first; generated build caches are intentionally omitted.
SOURCE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_INPUT="${1:-}"

if [[ -z "$TARGET_INPUT" ]]; then
  echo "Usage: $0 /absolute/path/to/VerilogIDE_Native_Xcode" >&2
  exit 2
fi
if [[ ! -d "$TARGET_INPUT" ]]; then
  echo "ERROR: target directory does not exist: $TARGET_INPUT" >&2
  exit 2
fi
TARGET="$(cd "$TARGET_INPUT" && pwd)"

if [[ ! -f "$SOURCE_ROOT/VerilogIDE.xcodeproj/project.pbxproj" ]]; then
  echo "ERROR: the extracted update does not contain VerilogIDE.xcodeproj" >&2
  exit 2
fi
if [[ ! -f "$TARGET/VerilogIDE.xcodeproj/project.pbxproj" ]]; then
  echo "ERROR: target does not look like a VerilogIDE Xcode project: $TARGET" >&2
  exit 2
fi
if [[ "$SOURCE_ROOT" == "$TARGET" ]]; then
  echo "ERROR: source and target are the same directory; run this from the extracted update." >&2
  exit 2
fi

BACKUP="${TARGET%/*}/$(basename "$TARGET")_backup_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP"

RSYNC_EXCLUDES=(
  --exclude 'build/'
  --exclude '.build/'
  --exclude '.git/'
  --exclude 'xcuserdata/'
  --exclude '*.xcuserstate'
  --exclude '.DS_Store'
)

# Back up the existing source/configuration, then overlay the delivered update.
rsync -a "${RSYNC_EXCLUDES[@]}" "$TARGET/" "$BACKUP/"
rsync -a "${RSYNC_EXCLUDES[@]}" "$SOURCE_ROOT/" "$TARGET/"

# Remove only regenerable Xcode/SwiftPM caches so Xcode creates a clean build.
rm -rf "$TARGET/build/DerivedData" "$TARGET/Packages/VerilogIDECore/.build"

printf '\nUpdate installed.\nBackup: %s\nProject: %s\n' "$BACKUP" "$TARGET"
open "$TARGET/VerilogIDE.xcodeproj"
