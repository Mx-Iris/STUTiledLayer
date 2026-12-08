# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

STUTiledLayer is a high-performance tiled CALayer replacement for rendering large content (long lists, text). Unlike CATiledLayer, it renders the first visible frame synchronously (no flicker), then asynchronously pre-renders tiles ahead of the scroll direction using `NSPurgeableData` for memory-efficient caching.

Originally by Stephan Tolksdorf (2016–2018), now maintained with added multi-platform support (iOS 13+, macOS 10.15+, visionOS 1.0+, Mac Catalyst).

## Build

Single framework target `STUTiledLayer`. It builds as a static Xcode framework and is also distributed as a binary `xcframework` through Swift Package Manager (see `Package.swift` and `Scripts/build-xcframework.sh`). Consumers link it without embedding the framework. The package library product keeps automatic linkage selection.

```bash
# Build (Debug, iOS Simulator)
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift

# Build (macOS)
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
```

### Binary distribution (Swift Package Manager)

`Package.swift` exposes `STUTiledLayer` as a `.binaryTarget` pointing at an `xcframework` zip attached to a GitHub Release. Rebuild and re-zip the artifact with:

```bash
./Scripts/build-xcframework.sh
```

This archives every installed platform slice (iOS device + simulator, macOS, Mac Catalyst, visionOS device + simulator), combines them into `build/STUTiledLayer.xcframework`, zips it, and prints the SPM checksum. Any platform whose runtime isn't installed is skipped with a warning (e.g. visionOS when its platform component isn't downloaded). Pass `STU_PLATFORMS` (comma-separated slice labels, e.g. `iOS,iOS-Simulator,macOS,macCatalyst`) to restrict the slice set.

Releases are automated by the **Release** GitHub Actions workflow (`.github/workflows/release.yml`), triggered via `workflow_dispatch` with a version number. CI builds the xcframework (4 slices; visionOS is skipped on the runner via `STU_PLATFORMS`), rewrites the `url`/`checksum` in `Package.swift`, commits, tags, pushes, and publishes the Release. The tag is created after the checksum is written, so it always matches the published artifact. To publish manually instead, run the script, upload `build/STUTiledLayer.xcframework.zip` to a new GitHub Release, then update the `url` and `checksum` in `Package.swift`.

Note: the repo is currently private, so SPM cannot fetch the binary artifact anonymously (GitHub returns 404 for private release assets even with a token, and SPM only uses the browser download URL). Distribution works once the repo is made public.

The `STUTiledLayerTests` target and shared scheme run macOS unit tests through the
public layer and drawing-block interfaces, without launching the example app.
Tests compare rendered pixels with a full redraw and verify the drawing area
needed after moving cached content. They also host tiled layers in AppKit view
and layer hierarchies (flipped and unflipped views, `NSScrollView`, clipping
containers) to check which tiles become visible and in which order, check that
partial redraws match a complete redraw and draw only the invalidated area, and
check prerender scheduling. The scheduling tests tell prerendering apart by the
`QOS_CLASS_USER_INITIATED` queue it runs on and wait for it with short timeouts. Use an
isolated DerivedData directory. Xcode 27.2 rejects the 10.15 macOS deployment
target when testing; run the tests with Xcode 26 (`DEVELOPER_DIR`) until the
deployment target is raised.

AppKit visible-region tracking and the macOS memory pressure monitor are
described in `docs/internal/appkit-visible-bounds-tracking.md`.

### Performance benchmark

`Benchmarks/TiledLayerBenchmark.swift` measures first display, scrolling at 120
frames per second and single-cell edits for every tile size mode, with a light
and a heavy spreadsheet-like workload. Run it with
`Scripts/run-benchmark.sh <derived-data-path> [modes=automatic,medium] [workloads=heavy]`;
it builds the Release framework into the given derived data path, compiles the
benchmark against it and prints main-thread timings, how much was drawn
synchronously versus prerendered, and the memory footprint. Timings depend on
machine load, so compare runs made back to back on the same machine; the drawn
area and call counts are deterministic.

## Architecture

### Core implementation: `STUTiledLayer/STUTiledLayer.mm` (~1850 lines, Objective-C++)

The public `STUTiledLayer` class is a thin Objective-C shell. All logic lives in the C++ `TiledLayer` class (PIMPL pattern) inside `stu_label` namespace:

- **`TiledLayer`** — owns tiles, manages layout/display cycle, drives pre-rendering
- **`Tile`** (nested class) — one tile: holds a `PurgeableImage`, a `STUTileLayer`, a dispatch task, and a `CancellationFlag`
- **Rendering flow**: `layoutSublayers` → `TiledLayer::layout()` (compute visible rect, schedule async pre-renders) → `display` → `TiledLayer::display()` (sync-render remaining visible tiles via `dispatch_apply`)
- Pre-rendering uses `QOS_CLASS_USER_INITIATED` queue with up to 2–4 concurrent tasks (half the processors). It fills the sector ahead of the last scroll direction, also after `display()` and after each task finishes, so it continues when scrolling stops until that sector is complete. Invalidation, memory release and tile resizing clear the remembered direction, so prerendering resumes with the next scroll

### Generic C++ support code: the STUFoundation package

The generic `stu` layer (`Vector`, `Optional`, `ArrayRef`, `FunctionRef`,
`ArenaAllocator`, `Assert.h`, `Config.h`, …) is not in this repository. It comes from
the public Swift package [STUFoundation](https://github.com/Mx-Iris/STUFoundation)
(`upToNextMinorVersion` from 0.1.0, pinned in
`STUTiledLayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`),
which the `STUTiledLayer` target links. Include its headers with the `stu/` prefix
(`#import "stu/Vector.hpp"`): bare names only resolve for this target's own headers
through Xcode's header map. Xcode prelinks the package into one object inside the static
framework, so the xcframework needs no extra dependency. Change generic code in
STUFoundation, publish a new version, then update the pin here; to work on both at
once, add a local STUFoundation checkout to the project (Xcode prefers a local package
with the same name). The proposal is `docs/superpowers/specs/2026-12-08-stu-foundation.md`.

### Key support files under `STUTiledLayer/stu/`

`STUTiledLayer/stu/` only holds the project layer (namespace `stu_label`): geometry on
CoreGraphics types (`Rect.hpp`, `CoreGraphicsUtils`), `PurgeableImage`,
`LayerVisibleBoundsObserver`, `CancellationFlag`, `Once`, `InputClamping` and the
platform helpers below.

- **`PurgeableImage.hpp/.mm`** — `NSPurgeableData`-backed pixel storage; tiles auto-evict under memory pressure
- **`LayerVisibleBoundsObserver.hpp/.mm`** — KVO-based visible-bounds tracking that triggers pre-rendering
- **`STUMultiplePlatformDefines.h`** — cross-platform type aliases (`STUView`, `STUWindow`, `STUColor`, etc.)
- **`STUObjCRuntimeWrappers-no-ARC.m`** — ObjC runtime helpers compiled without ARC (`-fno-objc-arc`)

### Language & build details

- C++ standard: `gnu++2b` (target) / `gnu++20` (project)
- ARC enabled globally except `STUObjCRuntimeWrappers-no-ARC.m`
- `BUILD_LIBRARY_FOR_DISTRIBUTION = YES` (ABI-stable framework)
- `Config.xcconfig` lists extra warning flags but is **not** wired up as a base configuration; the target's `WARNING_CFLAGS` build setting still contains `$(inherited) -Wno-nullability-completeness` for this target's own headers; STUFoundation's headers silence that warning themselves
- The `stu`, `stu_config` and `stu_assert` Clang modules come from STUFoundation's module map
- `STUMemoryPressureMonitor.m` is compiled only for native macOS. Screen categories live with the referenced functions in `STUMainScreenProperties.m`, and the AppKit animation category lives in `CoreAnimationUtils.mm`, so static linking retains them without category-only archive members.

## API Surface

`STUTiledLayer.h` exposes these properties:
- `drawingBlock` — the block called to draw tile content into a `CGContext`
- `imageFormat` — optional pixel format configuration for tile bitmaps
- `tileSizeMode` / `customTileSize` — automatic or explicit tile dimensions

Refresh methods:
- `setNeedsRedraw` — invalidate all cached images
- `setNeedsRedrawInRect:` (`setNeedsRedrawIn(_:)` in Swift) — redraw a rect; visible tiles keep
  their cached pixels outside it (rounded out to whole pixels) and only the rect is drawn again
- `moveContentsInRect:byOffset:` (`moveContents(in:by:)` in Swift) — reuse cached
  images for a rectangle translation and redraw uncovered or unavailable tiles

Content movement must remain generic. Row/column insertion, cell semantics,
frozen-pane coordinate conversion, and application refresh policy belong in the
host project's tiled view, not in this library. The source proposal and API
contract are linked from `docs/README.md` and `README.md`.
