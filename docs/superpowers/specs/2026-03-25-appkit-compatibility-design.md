# AppKit Compatibility Fixes for STUTiledLayer

## Background

STUTiledLayer was extracted from STULabel, which only supported UIKit. The project has been adapted for multi-platform (iOS, macOS, visionOS) with type aliases and platform abstractions, but several AppKit-specific behaviors remain unhandled. This spec addresses all identified issues.

## Problem Summary

1. **macOS notification registration is empty** — no memory pressure or window state handling
2. **Coordinate system mismatch** — AppKit NSView can be flipped or unflipped; the tile system assumes ULO (UIKit convention)
3. **NSClipView detection** — works but lacks validation
4. **Private API usage** — `_pushGraphicsContext:` / `_popGraphicsContext` from STULabel extraction
5. **Multi-monitor screen parameter changes** — not monitored

## Design

### 1. STUMemoryPressureMonitor (new file, macOS only)

A singleton that bridges GCD memory pressure events into NSNotification, so `registerTiledLayer` can use a uniform notification-based approach on both platforms.

**File**: `STUTiledLayer/stu/STUMemoryPressureMonitor.h` and `.m`

**Behavior**:
- Activates on framework load via `+load`
- Creates a `dispatch_source_t` with `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` on the main queue, listening for `DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL`
- When triggered, posts `STUDidReceiveMemoryPressureNotification` on `NSNotificationCenter.defaultCenter`
- Singleton lifecycle — lives for the entire process, no teardown needed

**Public API**:
```objc
// STUMemoryPressureMonitor.h
#if TARGET_OS_OSX
FOUNDATION_EXTERN NSNotificationName const STUDidReceiveMemoryPressureNotification;
#endif
```

No class interface needed in the public header — just the notification name. The `+load` method handles initialization.

### 2. macOS Notification Registration in registerTiledLayer

**File**: `STUTiledLayer.mm`, inside `registerTiledLayer`

Replace the empty `#if TARGET_OS_OSX` block with:

```
STUDidReceiveMemoryPressureNotification  → releaseMemoryOfAllTiledLayers()
NSApplicationDidHideNotification         → applicationDidEnterBackground = true;
                                            releaseMemoryOfAllTiledLayers()
NSApplicationDidUnhideNotification       → applicationDidEnterBackground = false;
NSApplicationDidChangeScreenParametersNotification → forAllTiledLayers setNeedsLayout
```

This mirrors the iOS block's structure (memory warning + background/foreground + screen changes).

### 3. Coordinate System: Force ULO Internally

**Goal**: The internal tile system always operates in ULO (origin top-left) pixel coordinates. The `drawingBlock` always receives ULO coordinates regardless of platform or view flip state.

**3a. Ensure tile sublayer positioning is ULO**

**File**: `STUTiledLayer.mm`, ObjC `@implementation` section

On macOS, override `isGeometryFlipped` to return `YES` when the hosting NSView is not flipped. This ensures tile sublayers (STUTileLayer instances) are always positioned with origin at top-left.

On iOS, UIKit already sets `geometryFlipped = YES` on UIView-backed layers. No change needed.

Implementation: In `TiledLayer::layout()`, detect the hosting view's flip state and update `self.geometryFlipped` accordingly.

**3b. Detect hosting view flip state**

**File**: `LayerVisibleBoundsObserver.hpp/.mm`

Add a method `isHostViewFlipped()` to `LayerVisibleBoundsObserver`:
- Traverse the superlayer chain to find the nearest view-backed layer (already tracked via `isViewLayer()`)
- Cast its delegate to `STUView*` and check `isFlipped` (NSView) or return `YES` (UIView, always flipped)
- Cache the result; update when superlayer chain changes

**3c. Flip visibleBounds when host view is unflipped**

**File**: `STUTiledLayer.mm`, in `updateSizeAndVisibleBounds()`

After converting `visibleBounds` to pixel coordinates, if `isHostViewFlipped_` is `NO` (macOS unflipped view):

```
flipped.y.start = size_.height - original.y.end
flipped.y.end   = size_.height - original.y.start
```

Also negate `lastVisibleBoundsCenterDelta_.y` — because in LLO, scrolling "up" (toward top of content) increases Y, but in ULO it decreases Y. The pre-render direction logic depends on the sign of this delta.

**3d. Update geometryFlipped in layout**

**File**: `STUTiledLayer.mm`, in `layout()`

After `updateSizeAndVisibleBounds()` determines the flip state, call `[self setGeometryFlipped:needsGeometryFlip]` where `needsGeometryFlip` is `YES` on macOS when the host view is not flipped, `NO` otherwise.

On iOS this is a no-op (UIKit manages it).

### 4. NSClipView Detection Hardening

**File**: `LayerVisibleBoundsObserver.mm`, in `addMissingSuperlayerObservers()`

Add a debug assertion after detecting a scroll view layer:

```cpp
if (isUIScrollViewLayer) {
    STU_DEBUG_ASSERT(layer.masksToBounds);
    rootSuperlayerIsScrollViewLayer_ = true;
    return;
}
```

No logic change. This catches misconfigured NSClipView instances in debug builds.

### 5. Remove Unused Private API Functions

**File**: `STUMultiplePlatformAdapter.h` and `.m`

Remove the following three functions entirely:
- `STUGraphicsGetCurrentContext()`
- `STUGraphicsPushContext(CGContextRef)`
- `STUGraphicsPopContext()`

These are STULabel remnants. Grep confirms zero call sites within STUTiledLayer. The macOS implementation of `STUGraphicsPushContext` uses private API (`_pushGraphicsContext:`), which is an App Store rejection risk.

Also review `STUMultiplePlatformAdapter.h/.m` for any other STULabel-only declarations (e.g., `NSImage` category methods for `CGImage`/`CIImage`) and remove if unused.

### 6. Multi-Monitor Screen Parameter Changes

Handled by the `NSApplicationDidChangeScreenParametersNotification` listener added in section 2. When display configuration changes (monitor connected/disconnected, resolution change), all tiled layers trigger `setNeedsLayout()`, which recalculates `screenSize_`, `tileSize_`, and `displayScale_`.

## Files Changed

| File | Change |
|------|--------|
| `stu/STUMemoryPressureMonitor.h` (new) | Notification name declaration |
| `stu/STUMemoryPressureMonitor.m` (new) | Singleton + GCD dispatch source |
| `STUTiledLayer.mm` | macOS notifications, geometryFlipped, visibleBounds flip |
| `stu/LayerVisibleBoundsObserver.hpp` | Add `isHostViewFlipped()` method |
| `stu/LayerVisibleBoundsObserver.mm` | Implement flip detection, add debug assert |
| `stu/STUMultiplePlatformAdapter.h` | Remove unused function declarations |
| `stu/STUMultiplePlatformAdapter.m` | Remove unused function implementations |

## Out of Scope

- `NSCoder` category methods in `STUMultiplePlatformAdapter` — may be STULabel remnants but are harmless
- `NSImage`/`NSView` category methods — review during implementation, remove if unused
- `NSWorkspaceDidSleepNotification` for system sleep — `applicationDidEnterBackground` is sufficient with hide/unhide
- Smooth zoom support — the existing `zoomScale_` mechanism is adequate
