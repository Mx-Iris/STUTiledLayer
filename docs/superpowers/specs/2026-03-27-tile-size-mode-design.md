# Tile Size Mode Design Spec

## Summary

Add configurable tile size modes to `STUTiledLayer`, allowing users to choose between the existing automatic calculation, three square presets (small/medium/large), and a fully custom size.

## Motivation

The current automatic tile size calculation is optimized for vertical scrolling of long content (wide tiles, ~1/3 screen area). For use cases like 2D panning, spreadsheets, or maps, square tiles (like Numbers' 640×640) are more appropriate. Making tile size configurable turns STUTiledLayer into a more general-purpose CATiledLayer replacement.

## Public API

### Enum

```objc
typedef NS_ENUM(uint8_t, STUTileSizeMode) {
  STUTileSizeModeAutomatic = 0,  // Existing screen-based calculation
  STUTileSizeModeSmall,          // 128×128 points
  STUTileSizeModeMedium,         // 256×256 points
  STUTileSizeModeLarge,          // 512×512 points
  STUTileSizeModeCustom          // User-specified via customTileSize
};
```

### Properties on STUTiledLayer

```objc
/// Controls how tile sizes are determined. Default is STUTileSizeModeAutomatic.
@property (nonatomic) STUTileSizeMode tileSizeMode;

/// The custom tile size in points. Only used when tileSizeMode is STUTileSizeModeCustom.
/// Each dimension is clamped to [32, 1024] points.
@property (nonatomic) CGSize customTileSize;
```

### Units

All sizes are in **points**. Internally multiplied by `displayScale_` to get pixel values, consistent with how CATiledLayer's `tileSize` works.

### Preset values

| Mode | Points | Pixels @2x | Pixels @3x |
|------|--------|-----------|-----------|
| Small | 128×128 | 256×256 | 384×384 |
| Medium | 256×256 | 512×512 | 768×768 |
| Large | 512×512 | 1024×1024 | 1536×1536 |

### Clamping (Custom mode only)

- Minimum: 32×32 points per dimension
- Maximum: 1024×1024 points per dimension
- Width and height are clamped independently

## Internal Implementation

### New members in C++ TiledLayer class

```cpp
STUTileSizeMode tileSizeMode_{STUTileSizeModeAutomatic};
CGSize customTileSize_{};  // In points, only used when mode == Custom
```

### Modified: updateScreenSizeAndTileSize()

```
if mode == Automatic:
    run existing calculation (unchanged)
else:
    resolve points value from mode (preset constant or customTileSize_)
    clamp if Custom
    tileSize_ = Size{round(points.width * displayScale_),
                      round(points.height * displayScale_)}
```

Screen size tracking (`screenSize_`) is still updated regardless of mode, since `visibleTilesRectMultiple()` uses it.

### ObjC property forwarding

The `@implementation STUTiledLayer` section already forwards `imageFormat` to the C++ layer via `impl()`. The new properties follow the same pattern:

- `tileSizeMode` setter: store value, call `resizeTiles(size_)` to trigger re-layout
- `customTileSize` setter: store value, only call `resizeTiles(size_)` if current mode is Custom

### Files changed

1. **STUTiledLayer.h** — add enum + 2 property declarations
2. **STUTiledLayer.mm** — add members, modify `updateScreenSizeAndTileSize()`, add ObjC accessors

No changes needed to tile layout, pre-rendering, or PurgeableImage logic.

## Behavioral Notes

- Default behavior is unchanged (`STUTileSizeModeAutomatic`).
- Changing `tileSizeMode` at runtime triggers `resizeTiles()`, which handles tile content migration (existing logic).
- Setting `customTileSize` while mode is not Custom is a no-op (value is stored but no resize triggered).
- When `displayScale_` is not yet known (layer not on screen), tile size resolution is deferred to `layout()`.
