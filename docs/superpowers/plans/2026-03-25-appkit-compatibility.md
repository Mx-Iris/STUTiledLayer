# AppKit Compatibility Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix all AppKit compatibility issues so STUTiledLayer works correctly on macOS with both flipped and unflipped NSViews, handles memory pressure, and contains no private API calls.

**Architecture:** Six independent-to-partially-dependent tasks. Task 1 (dead code removal) is fully independent. Tasks 2-3 (memory monitor + notification registration) form a pair. Tasks 4-5 (flip detection + coordinate flip) form a pair. Task 6 is the final build verification. No test target exists in this project, so verification is compile-only across platforms.

**Tech Stack:** Objective-C++, C++20, CALayer/QuartzCore, GCD, AppKit/UIKit

**Spec:** `docs/superpowers/specs/2026-03-25-appkit-compatibility-design.md`

---

### Task 1: Remove unused STULabel remnants from STUMultiplePlatformAdapter

**Files:**
- Modify: `STUTiledLayer/stu/STUMultiplePlatformAdapter.h`
- Modify: `STUTiledLayer/stu/STUMultiplePlatformAdapter.m`

- [ ] **Step 1: Remove dead declarations from header**

In `STUMultiplePlatformAdapter.h`, remove:

1. The `NSImage (STUMultiplePlatformAdapter_AppKit)` category (lines 22-25)
2. The `NSCoder (STUMultiplePlatformAdapter_AppKit)` category (lines 30-37)
3. The three function declarations (lines 41-43): `STUGraphicsGetCurrentContext`, `STUGraphicsPushContext`, `STUGraphicsPopContext`
4. The `NSCoder (STUMultiplePlatformAdapter)` category (lines 46-49)

Keep:
- `STUEdgeInsetsEqualToEdgeInsets` declaration (line 40) — verify if used first via grep. If unused, remove too.
- `NSView (STUMultiplePlatformAdapter_AppKit)` category (lines 26-28) — `+inheritedAnimationDuration` is used by `CoreAnimationUtils.hpp`

- [ ] **Step 2: Remove dead implementations from .m**

In `STUMultiplePlatformAdapter.m`, remove:

1. The private `NSGraphicsContext` category declaration (lines 12-16)
2. `STUGraphicsGetCurrentContext` implementation (lines 18-26)
3. `STUGraphicsPushContext` implementation (lines 37-45)
4. `STUGraphicsPopContext` implementation (lines 46-54)
5. `NSImage (STUMultiplePlatformAdapter_AppKit)` implementation (lines 59-70)
6. `NSCoder (STUMultiplePlatformAdapter_AppKit)` implementation (lines 77-96)
7. `NSCoder (STUMultiplePlatformAdapter)` implementation (lines 102-122)
8. If `STUEdgeInsetsEqualToEdgeInsets` was removed from header, remove its implementation (lines 28-36) too.

Keep:
- `NSView (STUMultiplePlatformAdapter_AppKit)` implementation (lines 71-75)

- [ ] **Step 3: Build iOS Simulator to verify no regressions**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors

- [ ] **Step 4: Build macOS to verify no regressions**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors

- [ ] **Step 5: Commit**

```bash
git add STUTiledLayer/stu/STUMultiplePlatformAdapter.h STUTiledLayer/stu/STUMultiplePlatformAdapter.m
git commit -m "Remove unused STULabel remnants from STUMultiplePlatformAdapter

Remove STUGraphicsPush/Pop/GetCurrentContext (macOS impl used private
API _pushGraphicsContext:), NSImage CGImage/CIImage category, and
NSCoder encode/decode categories. All had zero call sites."
```

---

### Task 2: Create STUMemoryPressureMonitor

**Files:**
- Create: `STUTiledLayer/stu/STUMemoryPressureMonitor.h`
- Create: `STUTiledLayer/stu/STUMemoryPressureMonitor.m`

- [ ] **Step 1: Create header file**

Create `STUTiledLayer/stu/STUMemoryPressureMonitor.h`:

```objc
// Copyright 2026 STUTiledLayer

#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if TARGET_OS_OSX

FOUNDATION_EXTERN NSNotificationName const STUDidReceiveMemoryPressureNotification;

/// Bridges macOS GCD memory pressure events to NSNotification.
/// Call +startIfNeeded once; the monitor lives for the process lifetime.
@interface STUMemoryPressureMonitor : NSObject
+ (void)startIfNeeded;
@end

#endif
```

- [ ] **Step 2: Create implementation file**

Create `STUTiledLayer/stu/STUMemoryPressureMonitor.m`:

```objc
// Copyright 2026 STUTiledLayer

#import "STUMemoryPressureMonitor.h"

#if TARGET_OS_OSX

#import <dispatch/dispatch.h>

NSNotificationName const STUDidReceiveMemoryPressureNotification =
    @"STUDidReceiveMemoryPressureNotification";

@implementation STUMemoryPressureMonitor

+ (void)startIfNeeded {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_source_t source = dispatch_source_create(
            DISPATCH_SOURCE_TYPE_MEMORYPRESSURE, 0,
            DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL,
            dispatch_get_main_queue());
        if (!source) return;
        dispatch_source_set_event_handler(source, ^{
            [NSNotificationCenter.defaultCenter
                postNotificationName:STUDidReceiveMemoryPressureNotification
                              object:nil];
        });
        dispatch_activate(source);
        // Source lives forever — intentionally no cancel/release.
    });
}

@end

#endif
```

- [ ] **Step 3: Build macOS to verify**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
```
Expected: success (Xcode file-system sync auto-includes new files)

- [ ] **Step 4: Commit**

```bash
git add STUTiledLayer/stu/STUMemoryPressureMonitor.h STUTiledLayer/stu/STUMemoryPressureMonitor.m
git commit -m "Add STUMemoryPressureMonitor for macOS memory pressure notifications

Bridges GCD DISPATCH_SOURCE_TYPE_MEMORYPRESSURE to NSNotification
so TiledLayer can use uniform notification-based approach on all
platforms. Lazily initialized via +startIfNeeded."
```

---

### Task 3: Register macOS notifications in registerTiledLayer

**Files:**
- Modify: `STUTiledLayer/STUTiledLayer.mm:1253-1254`

- [ ] **Step 1: Add import for STUMemoryPressureMonitor**

At the top of `STUTiledLayer.mm`, add within the existing imports (after the other `stu/` imports):

```objc
#if TARGET_OS_OSX
#import "stu/STUMemoryPressureMonitor.h"
#import <AppKit/AppKit.h>
#endif
```

- [ ] **Step 2: Fill in the macOS notification block**

Replace the empty `#if TARGET_OS_OSX` / `#endif` block (lines 1253-1254) with:

```objc
#if TARGET_OS_OSX
        [STUMemoryPressureMonitor startIfNeeded];
        NSNotificationCenter* const notificationCenter = NSNotificationCenter.defaultCenter;
        NSOperationQueue* const mainQueue = NSOperationQueue.mainQueue;
        [notificationCenter addObserverForName:STUDidReceiveMemoryPressureNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:NSApplicationDidHideNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          releaseMemoryOfAllTiledLayers();
        }];
        [notificationCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                        object:nil queue:mainQueue
                                    usingBlock:^(NSNotification* notification __unused) {
          forAllTiledLayers([](TiledLayer& tiledLayer) {
            tiledLayer.setNeedsLayout();
          });
        }];
#endif
```

- [ ] **Step 3: Build macOS**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors

- [ ] **Step 4: Build iOS Simulator to verify no regressions**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors

- [ ] **Step 5: Commit**

```bash
git add STUTiledLayer/STUTiledLayer.mm
git commit -m "Register macOS memory pressure, hide, and screen change notifications

On hide: release non-visible tile memory (no applicationDidEnterBackground
flag — macOS hide is not equivalent to iOS background).
On screen parameter change: trigger layout on all tiled layers."
```

---

### Task 4: Add flip state detection to LayerVisibleBoundsObserver

**Files:**
- Modify: `STUTiledLayer/stu/LayerVisibleBoundsObserver.hpp:117-124`
- Modify: `STUTiledLayer/stu/LayerVisibleBoundsObserver.mm:123-140`

- [ ] **Step 1: Add isHostViewFlipped field and method to .hpp**

In `LayerVisibleBoundsObserver.hpp`, add the field `isHostViewFlipped_` and public method. Insert the method declaration in the public section (after `screen()` at ~line 58), and the field in the private section (after `rootSuperlayerIsScrollViewLayer_` at ~line 123):

Public method (after line 58):
```cpp
  bool isHostViewFlipped() const { return isHostViewFlipped_; }
```

Private field (after line 123, alongside `rootSuperlayerIsScrollViewLayer_`):
```cpp
  bool isHostViewFlipped_{true}; // Default true (matches iOS/UIKit behavior)
```

- [ ] **Step 2: Update flip cache in addMissingSuperlayerObservers**

In `LayerVisibleBoundsObserver.mm`, in `addMissingSuperlayerObservers()` (line 123+), add flip detection logic. After the `do { ... } while` loop that builds the superlayer chain, update the cached flip state by traversing the superlayers to find the nearest view-backed layer:

Insert after the existing `do...while` loop (after line 139), before the closing `}`:

```cpp
  // Update host view flip state.
#if TARGET_OS_OSX
  isHostViewFlipped_ = true; // Default if no view found
  for (SuperlayerRef& sl : superlayers_.reversed()) {
    if (!sl.isViewLayer()) continue;
    isHostViewFlipped_ = static_cast<NSView*>(sl.layer().unretained.delegate).isFlipped;
    break;
  }
#endif
```

On iOS `isHostViewFlipped_` stays at the default `true` (compile-time constant, UIView is always flipped).

- [ ] **Step 3: Harden NSClipView masksToBounds check**

In `LayerVisibleBoundsObserver.mm`, in `addMissingSuperlayerObservers()`, modify the scroll view detection block. Currently (lines 132-137):

```cpp
    if (isUIScrollViewLayer) {
      rootSuperlayerIsScrollViewLayer_ = true;
      return;
    }
```

Change to:

```cpp
    if (isUIScrollViewLayer && layer.masksToBounds) {
      rootSuperlayerIsScrollViewLayer_ = true;
      return;
    }
```

This continues traversing if NSClipView does not masksToBounds.

- [ ] **Step 4: Build both platforms**

Run both in parallel:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```
Expected: both success

- [ ] **Step 5: Commit**

```bash
git add STUTiledLayer/stu/LayerVisibleBoundsObserver.hpp STUTiledLayer/stu/LayerVisibleBoundsObserver.mm
git commit -m "Add host view flip detection and harden NSClipView check

LayerVisibleBoundsObserver now caches isHostViewFlipped, queried
from the nearest view-backed superlayer's isFlipped on macOS.
NSClipView without masksToBounds no longer treated as scroll root."
```

---

### Task 5: Implement coordinate system adaptation in TiledLayer

**Files:**
- Modify: `STUTiledLayer/STUTiledLayer.mm`

This is the core change. Three modifications inside `TiledLayer`:
1. A new `isHostViewFlipped_` field + flip state change detection in `layout()`
2. Y-flip of `visibleBounds` in `updateSizeAndVisibleBounds()` for unflipped views
3. `geometryFlipped` management on the ObjC layer

- [ ] **Step 1: Add isHostViewFlipped_ field to TiledLayer**

In `STUTiledLayer.mm`, in the TiledLayer fields section (after `bool contentsScaleChanged_ : 1;` at ~line 1293), add:

```cpp
  bool isHostViewFlipped_{true};
```

- [ ] **Step 2: Add flip state change detection in layout()**

In `TiledLayer::layout()`, after the `screenScale_` setup (after line 177 `screenScale_ = 1;`) and BEFORE `const auto oldSize = size_;` (line 180), add:

```cpp
#if TARGET_OS_OSX
    {
      const bool hostViewFlipped = visibleBoundsObserver_.isHostViewFlipped();
      if (isHostViewFlipped_ != hostViewFlipped) {
        isHostViewFlipped_ = hostViewFlipped;
        [self setGeometryFlipped:!hostViewFlipped];
        removeAllTiles();
      }
    }
#endif
```

Logic: on macOS, when the host view is NOT flipped, set `geometryFlipped = YES` on the CALayer so tile sublayers are positioned ULO. When flipped (matching UIKit), `geometryFlipped = NO` (AppKit handles it via the view). If flip state changed since last layout, discard all tiles (they were rendered for the wrong coordinate orientation).

- [ ] **Step 3: Add Y-flip in updateSizeAndVisibleBounds()**

In `updateSizeAndVisibleBounds()`, AFTER the `bounds` clamping (after line 501 `bounds.y.end = bounds.y.start + height;`) and BEFORE the `newCenter` calculation (line 503), insert:

```cpp
#if TARGET_OS_OSX
    if (!isHostViewFlipped_) {
      // Convert from LLO (AppKit unflipped) to ULO (internal coordinate system).
      const SInt flippedYStart = size_.height - bounds.y.end;
      const SInt flippedYEnd = size_.height - bounds.y.start;
      bounds.y.start = flippedYStart;
      bounds.y.end = flippedYEnd;
    }
#endif
```

This must be BEFORE lines 503-510 where `newCenter`, `oldCenter`, and `lastVisibleBoundsCenterDelta_` are computed, so the delta is naturally in ULO space without separate negation.

- [ ] **Step 4: Initialize geometryFlipped in init**

In the ObjC `- (instancetype)init` method (~line 1348), after `impl.setContentsScale(scale);`, add the initial `geometryFlipped` setup:

```objc
#if TARGET_OS_OSX
    // Will be updated in layout() once the view hierarchy is known.
    // Default to NO (same as iOS behavior).
    self.geometryFlipped = NO;
#endif
```

- [ ] **Step 5: Build macOS**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors

- [ ] **Step 6: Build iOS Simulator to verify no regressions**

Run:
```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```
Expected: success, 0 errors. All `#if TARGET_OS_OSX` blocks are excluded.

- [ ] **Step 7: Commit**

```bash
git add STUTiledLayer/STUTiledLayer.mm
git commit -m "Implement coordinate system adaptation for unflipped macOS views

Detect host view flip state via LayerVisibleBoundsObserver. For
unflipped NSViews: set geometryFlipped=YES for ULO tile positioning,
flip visibleBounds Y before delta calculation. Flip state change
triggers removeAllTiles to avoid stale content."
```

---

### Task 6: Final cross-platform build verification

**Files:** None (verification only)

- [ ] **Step 1: Clean build iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk iphonesimulator -configuration Debug clean build 2>&1 | xcsift
```
Expected: success, 0 errors, 0 warnings

- [ ] **Step 2: Clean build macOS**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme STUTiledLayer -sdk macosx -configuration Debug clean build 2>&1 | xcsift
```
Expected: success, 0 errors, 0 warnings

- [ ] **Step 3: Verify git status is clean**

```bash
git status
git log --oneline -6
```

Expected: 5 new commits on top of the spec commits, working tree clean.
