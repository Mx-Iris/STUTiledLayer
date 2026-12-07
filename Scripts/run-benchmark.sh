#!/bin/bash
# Builds the Release macOS framework, compiles Benchmarks/TiledLayerBenchmark.swift against it and
# runs the benchmark. Build products go to the given derived data path, never to Xcode's default.
#
# Usage: Scripts/run-benchmark.sh <derived-data-path> [modes=automatic,medium] [workloads=heavy]
#
# Set DEVELOPER_DIR to choose the Xcode. The benchmark occupies several cores for about two
# minutes; run it on an otherwise idle machine and compare results from the same machine only.

set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 <derived-data-path> [modes=...] [workloads=...]" >&2
  exit 64
fi

derivedDataPath=$1
shift
repositoryRoot=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$derivedDataPath"
buildLog="$derivedDataPath/benchmark-build.log"

if ! xcodebuild -project "$repositoryRoot/STUTiledLayer.xcodeproj" -scheme STUTiledLayer \
    -configuration Release -destination 'platform=macOS' -derivedDataPath "$derivedDataPath" \
    build > "$buildLog" 2>&1; then
  grep -E ' error: |: error:' "$buildLog" >&2 || tail -20 "$buildLog" >&2
  echo "Building the framework failed; see $buildLog" >&2
  exit 1
fi

productsPath="$derivedDataPath/Build/Products/Release"
benchmarkExecutable="$derivedDataPath/TiledLayerBenchmark"
xcrun swiftc -O -swift-version 5 -F "$productsPath" -framework STUTiledLayer -lc++ \
  "$repositoryRoot/Benchmarks/TiledLayerBenchmark.swift" -o "$benchmarkExecutable"

uptime
"$benchmarkExecutable" "$@"
