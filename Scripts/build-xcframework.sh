#!/usr/bin/env bash
# Build STUTiledLayer.xcframework (macOS slice only).
#
# Output: <repo root>/build/STUTiledLayer.xcframework
#
# Re-run this script any time STUTiledLayer source changes. The output can be
# referenced from a consumer package's Package.swift via .binaryTarget(path:).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$REPO_ROOT/build"
ARCHIVE_PATH_MACOS="$BUILD_DIR/macOS.xcarchive"
XCFRAMEWORK_PATH="$BUILD_DIR/STUTiledLayer.xcframework"
PROJECT="$REPO_ROOT/STUTiledLayer.xcodeproj"
SCHEME="STUTiledLayer"

# Pipe xcodebuild output through xcsift when it's installed (per project
# convention in the consumer repo's CLAUDE.md). When xcsift is missing, run
# xcodebuild directly. `set -o pipefail` ensures real xcodebuild failures
# still propagate through either path.
run_xcodebuild() {
    if command -v xcsift >/dev/null 2>&1; then
        "$@" 2>&1 | xcsift
    else
        "$@"
    fi
}

echo "[build-xcframework] Cleaning previous artifacts..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "[build-xcframework] Archiving macOS slice..."
run_xcodebuild xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE_PATH_MACOS" \
    -configuration Release \
    SKIP_INSTALL=NO \
    BUILD_LIBRARY_FOR_DISTRIBUTION=YES

echo "[build-xcframework] Creating xcframework..."
run_xcodebuild xcodebuild -create-xcframework \
    -framework "$ARCHIVE_PATH_MACOS/Products/Library/Frameworks/STUTiledLayer.framework" \
    -output "$XCFRAMEWORK_PATH"

echo "[build-xcframework] Done."
echo "Artifact: $XCFRAMEWORK_PATH"
ls -la "$XCFRAMEWORK_PATH"
