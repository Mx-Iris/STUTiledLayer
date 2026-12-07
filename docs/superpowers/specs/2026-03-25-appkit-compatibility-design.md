# AppKit Compatibility Fixes for STUTiledLayer

> Companion implementation note: [AppKit visible bounds tracking](../../internal/appkit-visible-bounds-tracking.md) — sections 3a and 3c, and the memory pressure monitor, were implemented differently; see its "与设计的差异" section.

## Background

STUTiledLayer was extracted from STULabel, which only supported UIKit. The project has been adapted for multi-platform (iOS, macOS, visionOS) with type aliases and platform abstractions, but several AppKit-specific behaviors remain unhandled. This spec addresses all identified issues.

## Problem Summary

1. **macOS notification registration is empty** — no memory pressure or window state handling
2. **Coordinate system mismatch** — AppKit NSView can be flipped or unflipped; the tile system assumes ULO (UIKit convention)
3. **NSClipView detection** — works but lacks validation
4. **Private API usage and dead code** — STULabel remnants including private API calls
5. **Multi-monitor screen parameter changes** — not monitored

## iOS/visionOS Regression Risk

All macOS-specific logic is guarded by `#if TARGET_OS_OSX`. iOS and visionOS builds are unaffected by these changes. The only cross-platform changes are dead code removal in `STUMultiplePlatformAdapter` (confirmed zero call sites).

## Design

### 1. STUMemoryPressureMonitor (new file, macOS only)

A singleton that bridges GCD memory pressure events into NSNotification, so `registerTiledLayer` can use a uniform notification-based approach on both platforms.

**File**: `STUTiledLayer/stu/STUMemoryPressureMonitor.h` and `.m`

**Behavior**:
- Lazily initialized via `+startIfNeeded` (called from `registerTiledLayer`'s existing `dispatch_once`-equivalent pattern). NOT `+load` — avoids running at dyld load time when main queue may not be fully ready, and avoids creating a dispatch source when no STUTiledLayer is ever instantiated.
- Creates a `dispatch_source_t` with `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` on the main queue, listening for `DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL`
- When triggered, posts `STUDidReceiveMemoryPressureNotification` on `NSNotificationCenter.defaultCenter`
- Singleton lifecycle — lives for the entire process, no teardown needed

**Public API**:
```objc
// STUMemoryPressureMonitor.h
#if TARGET_OS_OSX
FOUNDATION_EXTERN NSNotificationName const STUDidReceiveMemoryPressureNotification;

@interface STUMemoryPressureMonitor : NSObject
+ (void)startIfNeeded;
@end
#endif
```

### 2. macOS Notification Registration in registerTiledLayer

**File**: `STUTiledLayer.mm`, inside `registerTiledLayer`

Replace the empty `#if TARGET_OS_OSX` block with:

```
[STUMemoryPressureMonitor startIfNeeded];

STUDidReceiveMemoryPressureNotification  → releaseMemoryOfAllTiledLayers()
NSApplicationDidHideNotification         → releaseMemoryOfAllTiledLayers()
                                           (do NOT set applicationDidEnterBackground)
NSApplicationDidChangeScreenParametersNotification → forAllTiledLayers setNeedsLayout
```

**Why no `applicationDidEnterBackground` on macOS**: macOS "Hide" (`Cmd+H`) is semantically different from iOS background — the app remains fully active and the user can unhide instantly via Mission Control. Setting `applicationDidEnterBackground = true` would disable all pre-rendering (lines 244, 260), causing visible rendering delays on unhide. On macOS we only release non-visible tile memory on hide, without disabling pre-rendering.

**Why no Unhide notification**: Without the `applicationDidEnterBackground` flag, there is no state to restore. Memory release on hide is a one-way optimization.

### 3. Coordinate System: Force ULO Internally

**Goal**: The internal tile system always operates in ULO (origin top-left) pixel coordinates. The `drawingBlock` always receives ULO coordinates regardless of platform or view flip state.

**3a. Detect hosting view flip state**

**File**: `LayerVisibleBoundsObserver.hpp/.mm`

Add a method `isHostViewFlipped()` to `LayerVisibleBoundsObserver`:
- Traverse the `superlayers_` vector to find the nearest view-backed layer (already tracked via `isViewLayer()`)
- On iOS: always return `YES` (UIView is always flipped) — compile-time constant
- On macOS: cast the view-backed layer's delegate to `NSView*` and return `isFlipped`
- Cache the result in a `bool isHostViewFlipped_` field
- Update the cache in `addMissingSuperlayerObservers()` when the superlayer chain is rebuilt

**When flip state changes** (layer moved between flipped/unflipped views): The superlayer chain rebuild triggers `_private_visibleBoundsMayHaveChanged()` → `setNeedsLayout()`. In `TiledLayer::layout()`, if the cached flip state differs from the observer's current value, call `removeAllTiles()` to discard all tiles rendered in the wrong coordinate system, then update the cached flag. This ensures no stale content with incorrect orientation is displayed.

**3b. Ensure tile sublayer positioning is ULO**

**File**: `STUTiledLayer.mm`

Use `setGeometryFlipped:` (not override) to control sublayer positioning. `STUTiledLayer` inherits from `STULayerWithNullDefaultActions` which returns `NSNull` for all default actions, so `setGeometryFlipped:` will NOT trigger implicit animations.

Set in `TiledLayer::layout()`, only when the value actually changes:
- On macOS with unflipped host view: `[self setGeometryFlipped:YES]`
- On macOS with flipped host view: `[self setGeometryFlipped:NO]` (AppKit handles it)
- On iOS: never call (UIKit manages it)

**3c. Flip visibleBounds when host view is unflipped**

**File**: `STUTiledLayer.mm`, in `updateSizeAndVisibleBounds()`

After converting `visibleBounds` to pixel coordinates and BEFORE computing `lastVisibleBoundsCenterDelta_`, if `isHostViewFlipped_` is `NO` (macOS unflipped view), flip Y:

```
flipped.y.start = size_.height - original.y.end
flipped.y.end   = size_.height - original.y.start
```

**The flip MUST be inserted before the delta calculation** (before the `newCenter`/`oldCenter` computation at ~line 503). This way `lastVisibleBoundsCenterDelta_` is naturally computed in ULO space and does NOT need separate negation. The pre-rendering direction logic (`d.y > 0` → prerender below) remains correct.

### 4. NSClipView Detection Hardening

**File**: `LayerVisibleBoundsObserver.mm`, in `addMissingSuperlayerObservers()`

When a scroll view class (NSClipView on macOS) is detected, check `masksToBounds`. If `!masksToBounds`, do not treat it as the scroll view root — continue traversing the superlayer chain:

```cpp
if (isUIScrollViewLayer) {
    if (layer.masksToBounds) {
        rootSuperlayerIsScrollViewLayer_ = true;
        return;
    }
    // NSClipView without masksToBounds — don't treat as root, keep traversing
}
```

This handles the edge case where a custom NSClipView subclass does not clip. On iOS, `UIScrollView` always has `clipsToBounds = YES`, so this is effectively a no-op.

### 5. Remove Unused STULabel Remnants

**File**: `STUMultiplePlatformAdapter.h` and `.m`

Remove the following, confirmed zero call sites within STUTiledLayer:

**Functions** (macOS implementation uses private API `_pushGraphicsContext:`):
- `STUGraphicsGetCurrentContext()`
- `STUGraphicsPushContext(CGContextRef)`
- `STUGraphicsPopContext()`

**NSImage category** (`NSImage (STUMultiplePlatformAdapter_AppKit)`):
- `CGImage` property
- `CIImage` property
- `STUImage` is never used in STUTiledLayer

**NSCoder category** (`NSCoder (STUMultiplePlatformAdapter_AppKit)` and `NSCoder (STUMultiplePlatformAdapter)`):
- `encodeCGPoint:forKey:`, `decodeCGPointForKey:`, etc.
- `encodeSTUEdgeInsets:forKey:`, `decodeSTUEdgeInsetsForKey:`
- Zero call sites; generic names risk category method conflicts

**Keep**:
- `NSView (STUMultiplePlatformAdapter_AppKit)` `+inheritedAnimationDuration` — used by `CoreAnimationUtils.hpp` (`inUIViewAnimation()`)

### 6. Multi-Monitor Screen Parameter Changes

Handled by the `NSApplicationDidChangeScreenParametersNotification` listener added in section 2. When display configuration changes (monitor connected/disconnected, resolution change), all tiled layers trigger `setNeedsLayout()`, which recalculates `screenSize_`, `tileSize_`, and `displayScale_`.

Note: `NSScreen.frame` origin is not `(0,0)` on secondary monitors, but `updateScreenSizeAndTileSize()` only uses `screenSize` (width/height), not origin. No issue.

## Files Changed

| File | Change |
|------|--------|
| `stu/STUMemoryPressureMonitor.h` (new) | Notification name + `+startIfNeeded` |
| `stu/STUMemoryPressureMonitor.m` (new) | GCD dispatch source singleton |
| `STUTiledLayer.mm` | macOS notifications, geometryFlipped, visibleBounds Y-flip, flip state change detection |
| `stu/LayerVisibleBoundsObserver.hpp` | Add `isHostViewFlipped()`, `isHostViewFlipped_` field |
| `stu/LayerVisibleBoundsObserver.mm` | Implement flip detection, NSClipView masksToBounds check |
| `stu/STUMultiplePlatformAdapter.h` | Remove dead code (functions, NSImage/NSCoder categories) |
| `stu/STUMultiplePlatformAdapter.m` | Remove dead code implementations |

## Interaction Between Fixes

- **Fix 3 + tile resize**: When flip state changes, `removeAllTiles()` is called before any resize logic. This prevents `resizeTiles()` from attempting to splice tiles rendered in the wrong coordinate orientation.
- **Fix 1 + Fix 6**: Screen parameter notification uses `forAllTiledLayers` which asserts main thread. The notification is delivered on main queue. Safe.
- **Fix 5 is independent** of all other fixes.

## Out of Scope

- `NSWorkspaceDidSleepNotification` for system sleep — worth considering as future optimization (pre-emptive release before wake) but not critical for correctness
- Smooth zoom support — the existing `zoomScale_` mechanism is adequate
