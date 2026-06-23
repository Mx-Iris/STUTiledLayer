#!/usr/bin/env bash
# Build STUTiledLayer.xcframework with a slice for every supported platform.
#
# Output (all under <repo root>/build):
#   STUTiledLayer.xcframework               - the multi-platform binary
#   STUTiledLayer.xcframework.zip           - zipped artifact for SPM distribution
#   STUTiledLayer.xcframework.zip.checksum  - the SPM binaryTarget checksum
#
# Target slices: iOS device + simulator, macOS, Mac Catalyst,
# visionOS device + simulator.
#
# Any platform whose toolchain/runtime isn't installed on this machine is
# skipped with a warning instead of failing the whole build (e.g. when the
# visionOS platform component hasn't been downloaded). Install the missing
# platform (Xcode > Settings > Components, or `xcodebuild -downloadPlatform
# visionOS`) and re-run to include it.
#
# Re-run this script whenever STUTiledLayer source changes. Then upload the zip
# to a GitHub Release and reference it from Package.swift via
# .binaryTarget(url:checksum:), pasting in the printed checksum.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$REPO_ROOT/build"
PROJECT="$REPO_ROOT/STUTiledLayer.xcodeproj"
SCHEME="STUTiledLayer"
FRAMEWORK_NAME="STUTiledLayer"
XCFRAMEWORK_PATH="$BUILD_DIR/$FRAMEWORK_NAME.xcframework"
ZIP_PATH="$XCFRAMEWORK_PATH.zip"
CHECKSUM_PATH="$ZIP_PATH.checksum"

# Each entry: "<label>|<xcodebuild destination>".
PLATFORMS=(
    "iOS|generic/platform=iOS"
    "iOS-Simulator|generic/platform=iOS Simulator"
    "macOS|generic/platform=macOS"
    "macCatalyst|generic/platform=macOS,variant=Mac Catalyst"
    "visionOS|generic/platform=visionOS"
    "visionOS-Simulator|generic/platform=visionOS Simulator"
)

# Optionally restrict to a subset of platforms via STU_PLATFORMS (a
# comma-separated list of labels), e.g.
# STU_PLATFORMS="iOS,iOS-Simulator,macOS,macCatalyst". When unset, all platforms
# are attempted. CI uses this to produce a deterministic slice set.
if [ -n "${STU_PLATFORMS:-}" ]; then
    IFS=',' read -ra wanted_labels <<< "$STU_PLATFORMS"
    filtered_platforms=()
    for entry in "${PLATFORMS[@]}"; do
        entry_label="${entry%%|*}"
        for wanted_label in "${wanted_labels[@]}"; do
            if [ "$entry_label" = "$wanted_label" ]; then
                filtered_platforms+=("$entry")
            fi
        done
    done
    PLATFORMS=("${filtered_platforms[@]}")
fi

# Pipe xcodebuild output through xcsift when it's installed (per project
# convention). When xcsift is missing, run xcodebuild directly. `set -o pipefail`
# ensures real xcodebuild failures still propagate through either path.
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

framework_arguments=()
built_labels=()
skipped_labels=()
for entry in "${PLATFORMS[@]}"; do
    label="${entry%%|*}"
    destination="${entry#*|}"
    archive_path="$BUILD_DIR/$label.xcarchive"
    framework_path="$archive_path/Products/Library/Frameworks/$FRAMEWORK_NAME.framework"
    echo "[build-xcframework] Archiving $label ($destination)..."
    # Allow a single platform to fail (e.g. its runtime isn't installed) without
    # aborting the whole script; success is detected by the produced framework.
    run_xcodebuild xcodebuild archive \
        -project "$PROJECT" \
        -scheme "$SCHEME" \
        -destination "$destination" \
        -archivePath "$archive_path" \
        -configuration Release \
        SKIP_INSTALL=NO \
        BUILD_LIBRARY_FOR_DISTRIBUTION=YES \
        CODE_SIGNING_REQUIRED=NO \
        CODE_SIGNING_ALLOWED=NO || true
    if [ -d "$framework_path" ]; then
        framework_arguments+=(-framework "$framework_path")
        built_labels+=("$label")
    else
        echo "[build-xcframework] WARNING: skipping $label (no framework produced; is the platform installed?)"
        skipped_labels+=("$label")
    fi
done

if [ ${#framework_arguments[@]} -eq 0 ]; then
    echo "[build-xcframework] ERROR: no slices were built." >&2
    exit 1
fi

echo "[build-xcframework] Creating xcframework from: ${built_labels[*]}"
xcodebuild -create-xcframework "${framework_arguments[@]}" -output "$XCFRAMEWORK_PATH"

echo "[build-xcframework] Zipping xcframework..."
# ditto reproduces the archive layout (symlinks, permissions) that SPM expects.
( cd "$BUILD_DIR" && ditto -c -k --keepParent "$FRAMEWORK_NAME.xcframework" "$FRAMEWORK_NAME.xcframework.zip" )

echo "[build-xcframework] Computing SPM checksum..."
# `swift package compute-checksum` is the canonical way; fall back to shasum
# (which produces the same SHA-256 hex digest) when no manifest is available yet.
checksum="$(swift package --package-path "$REPO_ROOT" compute-checksum "$ZIP_PATH" 2>/dev/null \
            || shasum -a 256 "$ZIP_PATH" | cut -d ' ' -f 1)"
printf '%s\n' "$checksum" > "$CHECKSUM_PATH"

echo "[build-xcframework] Done."
echo "  slices:      ${built_labels[*]}"
if [ ${#skipped_labels[@]} -gt 0 ]; then
    echo "  SKIPPED:     ${skipped_labels[*]} (platform not installed)"
fi
echo "  xcframework: $XCFRAMEWORK_PATH"
echo "  zip:         $ZIP_PATH"
echo "  checksum:    $checksum"
