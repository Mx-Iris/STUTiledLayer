# STUTiledLayer

A high-performance tiled `CALayer` replacement for rendering large content such as long lists and text.

Unlike `CATiledLayer`, STUTiledLayer renders the first visible frame **synchronously** (no flicker when appearing or resizing), then **asynchronously pre-renders** tiles ahead of the scroll direction. Tile bitmaps are cached in `NSPurgeableData`, so they are evicted automatically under memory pressure.

STUTiledLayer is derived from [STULabel](https://github.com/stephan-tolksdorf/STULabel) by Stephan Tolksdorf, extended with multi-platform support and Swift Package Manager distribution.

## Features

- **Synchronous first frame** — no flash of blank tiles on appearance or resize.
- **Asynchronous pre-rendering** ahead of the scroll direction (up to two tiles ahead per axis) on a `QOS_CLASS_USER_INITIATED` queue.
- **Memory-efficient cache** backed by `NSPurgeableData`; tiles auto-evict under memory pressure.
- **Larger tiles** than `CATiledLayer`, with configurable tile sizing.
- **Cancellable drawing** — the drawing block receives an `STUCancellationFlag` so stale, off-screen work can bail out early.
- **Configurable pixel format** for tile bitmaps via `imageFormat`.
- **Cached content movement** reuses existing pixels when a rectangular region moves.

## Requirements

| Platform | Minimum version |
| --- | --- |
| iOS | 13.0 |
| Mac Catalyst | 13.1 (Intel), 14.0 (Apple Silicon) |
| macOS | 10.15 (Intel), 11.0 (Apple Silicon) |
| visionOS | 1.0 |

> **Note:** The pre-built binary `xcframework` currently ships iOS (device + simulator), macOS, and Mac Catalyst slices. visionOS slices will be added in a future release; until then, build for visionOS from source.

## Installation

### Swift Package Manager

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/Mx-Iris/STUTiledLayer.git", from: "1.1.1"),
],
```

…then add `STUTiledLayer` to your target's dependencies:

```swift
.target(
    name: "YourTarget",
    dependencies: ["STUTiledLayer"]
),
```

Or in Xcode: **File ▸ Add Package Dependencies…** and enter the repository URL.

Starting with 1.1.1, the pre-built XCFramework contains **static frameworks**.
Link the package product from each target that uses it; no runtime embedding is
required. When adding the XCFramework manually, select **Do Not Embed**. Remove
any explicit **Embed Frameworks** entry left over from an earlier release.

The Swift Package library product continues to use automatic linkage selection;
its binary target supplies the static framework. Platform categories are compiled
alongside referenced functions so they are included when the static library is linked.

## Usage

```swift
import STUTiledLayer

let tiledLayer = STUTiledLayer()

// Called on demand to draw the content of `rect`.
tiledLayer.drawingBlock = { context, rect, cancellationFlag in
    // Draw the content for `rect` into `context`.
    // For long drawing, check `cancellationFlag` to abandon stale work.
}

tiledLayer.frame = CGRect(x: 0, y: 0, width: 1024, height: 100_000)
hostView.layer.addSublayer(tiledLayer)
```

`rect` is in points with the origin at the top left of the layer. It may cover a whole tile or
only part of one, and the context is limited to it, so drawing just the content inside `rect` is
enough. The block runs on several threads at once and must be thread-safe.

### Tile sizing

```swift
tiledLayer.tileSizeMode = .automatic   // default: wide tiles tuned for vertical scrolling
tiledLayer.tileSizeMode = .medium      // fixed 256×256 pt tiles (also .small / .large)

tiledLayer.tileSizeMode = .custom
tiledLayer.customTileSize = CGSize(width: 512, height: 512) // each dimension clamped to [32, 1024]
```

### Invalidation

```swift
tiledLayer.setNeedsRedraw()                  // invalidate every tile and redraw
tiledLayer.setNeedsRedrawIn(dirtyRectangle)  // redraw only the content inside a rect
```

`setNeedsRedrawIn(_:)` rounds the rect out to whole pixels, so pass the whole area whose
appearance changed, including strokes and antialiased edges. Tiles in the visible area keep their
cached pixels outside the rect and only the rect is drawn again, which keeps small edits cheap even
with large tiles.

### Moving cached content

The source checkout adds a generic content movement API. It is not included in the
1.1.1 binary release referenced by `Package.swift` yet.

```swift
let sourceRectangle = tiledLayer.bounds
let contentOffset = CGSize(width: 0, height: 20)

// Update the data read by the existing drawing block, then resize if necessary.
tiledLayer.bounds.size.height += contentOffset.height
tiledLayer.moveContents(in: sourceRectangle, by: contentOffset)
```

This moves **cached pixels**; the drawing block remains responsible for drawing
the updated content. Keep the same drawing block assigned, and make the data
update, bounds change, and move before the next layout/display cycle. Drawing
data must support concurrent access by the drawing block; an immutable snapshot
per draw is one option.

- Both arguments use points in the drawing block's coordinate space, whose
  origin is at the top left on every platform, including AppKit.
- Content outside the source and destination must remain unchanged. Report any
  additional edits with `setNeedsRedrawIn(_:)` **after** moving the cache.
- The vacated source area, boundary tiles, and missing or purged source images
  are redrawn on demand. Overlapping source and destination rectangles are supported.
- Whole matching tile images share their existing backing store. Other moves
  aligned to physical pixels assemble new tile images from the old ones without
  calling the drawing block for fully covered tiles. Fractional-pixel moves
  invalidate affected tiles; a rendering-scale change invalidates old-resolution images.
- Pending pre-render tasks are cancelled and awaited before reusing cached data.
  Call this method on the main thread, outside the drawing block. A drawing block
  that performs expensive work should respond to its cancellation flag.
- Empty rectangles and zero offsets do nothing. Nonfinite coordinates invalidate
  the cache conservatively.

The library only handles rectangles, offsets, and pixels. Document structure,
row/column insertion, frozen panes, and semantic invalidation belong in the host
project's tiled view.

See the [`Example`](Example) app for runnable demos (text, fractal, grid, redraw, tile-size, and a side-by-side comparison against `CATiledLayer`).

## Tests

The `STUTiledLayerTests` scheme runs unit tests on macOS 14 or later without
launching the example app. It compares cached moves against full redraws and
measures the area requested from the public drawing block. The framework's
deployment targets are unchanged.

```bash
xcodebuild test -project STUTiledLayer.xcodeproj -scheme STUTiledLayerTests \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /tmp/codex/DerivedData/STUTiledLayer CODE_SIGNING_ALLOWED=NO
```

See the [documentation index](docs/README.md) for design and implementation records.

## Building from source

The framework's internal C++ support code comes from the
[STUFoundation](https://github.com/Mx-Iris/STUFoundation) package (0.1.x), which
Xcode resolves from GitHub on the first build; `Package.resolved` pins the
version. The binary `xcframework` contains that code, so apps that use the
binary need no further dependency.

## Building the xcframework

To rebuild the binary artifact locally:

```bash
./Scripts/build-xcframework.sh
```

This archives every installed platform slice, combines them into `build/STUTiledLayer.xcframework`, zips it, and prints the Swift Package Manager checksum. Platforms whose runtime isn't installed are skipped with a warning. To restrict the slice set, pass `STU_PLATFORMS`, e.g.:

```bash
STU_PLATFORMS="iOS,iOS-Simulator,macOS,macCatalyst" ./Scripts/build-xcframework.sh
```

## Releasing

Releases are automated with GitHub Actions. Trigger the **Release** workflow manually (Actions ▸ Release ▸ Run workflow) and enter the version, e.g. `1.1.0`. The workflow:

1. builds the xcframework and computes its checksum,
2. updates `url` and `checksum` in `Package.swift`,
3. commits, tags the version, and pushes,
4. creates the GitHub Release and uploads the zip.

Because the tag is created **after** the checksum is written, the tag always points at a commit whose `Package.swift` matches the published artifact.

## Credits

STUTiledLayer is derived from [STULabel](https://github.com/stephan-tolksdorf/STULabel) by Stephan Tolksdorf. See [`NOTICE`](NOTICE) for attribution details.

## License

BSD 2-Clause License. See [`LICENSE`](LICENSE).
