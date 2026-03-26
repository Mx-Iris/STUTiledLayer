# STUTiledLayer Example App Design

## Overview

A dual-platform (iOS + macOS) example app demonstrating STUTiledLayer's performance, partial redraw capabilities, and comparison with CATiledLayer. The app is added as a new target in the existing `STUTiledLayer.xcodeproj`.

## Platform & Language

- **Platforms**: iOS + macOS (dual target, or single target with Multiplatform destination)
- **Language**: Swift (entire Example app)
- **Framework import**: `import STUTiledLayer` (ABI-stable framework, no bridging header needed)
- **Platform branching**: `#if os(iOS)` / `#if os(macOS)` conditional compilation
- **UI framework**: Pure UIKit (iOS) / AppKit (macOS), no SwiftUI

## Tab Structure (5 Tabs)

### Tab 1: Grid — Colored Checkerboard

- Virtual canvas: ~10,000 × 10,000 pt with colored grid cells
- Each cell draws its row/column coordinates, making tile boundaries visible
- Fast scrolling demonstrates asynchronous pre-rendering behavior
- Colors derived from row/column index for visual variety

### Tab 2: Text — Long Text Rendering

- Simulates a very long article/book using CoreText
- Multiple paragraphs with chapter headings, body text, varying font sizes
- Content height ~50,000 pt to demonstrate flicker-free synchronous first frame
- Rich text with styled headings (bold, larger font) and body paragraphs

### Tab 3: Fractal — Procedural Graphics (Mandelbrot Set)

- Mandelbrot set fractal rendering — CPU-intensive per-tile computation
- Supports pinch-to-zoom (iOS) / scroll-wheel zoom (macOS) to explore fractal detail
- Adjustable iteration count via slider in a control panel overlay
- Demonstrates the advantage of asynchronous pre-rendering for heavy workloads

### Tab 4: Redraw — Partial Redraw Demo

- **Tap interaction**: Tapping any area changes its color and increments a tap counter; only the tapped region redraws via `setNeedsRedraw(in:)`
- **Auto-updating regions**: Several "clock" cells on the canvas update every second, showing the current time via `setNeedsRedraw(in:)`
- **Redraw counter**: Each cell displays how many times it has been redrawn, proving that untouched tiles are not re-rendered

### Tab 5: Compare — STU vs CATiledLayer

- Side-by-side layout: left = STUTiledLayer, right = CATiledLayer, rendering identical content
- Synchronized scrolling between the two views
- Directly visible difference: STUTiledLayer renders the first frame synchronously (no flicker), CATiledLayer shows tiles appearing asynchronously
- Bottom stats bar showing: first-frame render time (measured via `CACurrentMediaTime()` around initial layout/display)

## File Structure

```
Example/
    AppDelegate.swift               // #if os(iOS) / #if os(macOS)
    SceneDelegate.swift             // iOS only, #if os(iOS)
    MainTabController.swift         // UITabBarController / NSTabViewController
    ── Demos/
        GridDemoViewController.swift
        TextDemoViewController.swift
        FractalDemoViewController.swift
        RedrawDemoViewController.swift
        CompareDemoViewController.swift
    ── Views/
        TiledScrollView.swift       // Shared scroll + STUTiledLayer container
        CATiledScrollView.swift     // CATiledLayer version for comparison
    ── Utils/
        DemoConstants.swift         // Canvas sizes, colors, constants
        PlatformAliases.swift       // typealias PlatformView = UIView/NSView etc.
    ── Resources/
        Assets.xcassets
        Info.plist
```

## Platform Abstraction

### PlatformAliases.swift

```swift
#if os(iOS)
import UIKit
typealias PlatformView = UIView
typealias PlatformViewController = UIViewController
typealias PlatformScrollView = UIScrollView
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#elseif os(macOS)
import AppKit
typealias PlatformView = NSView
typealias PlatformViewController = NSViewController
typealias PlatformScrollView = NSScrollView
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#endif
```

### Shared vs Platform-Specific Code

**Shared** (no platform branching):
- Drawing logic (CGContext-based drawing blocks)
- DemoConstants — canvas sizes, color palettes
- Mandelbrot computation
- Render statistics collection

**Platform-specific** (uses `#if os(iOS)` / `#if os(macOS)`):
- AppDelegate — UIApplication vs NSApplication lifecycle
- Tab container — UITabBarController vs NSTabViewController
- ScrollView internals — UIScrollView delegate vs NSClipView boundsDidChange
- Gestures — UITapGestureRecognizer vs NSClickGestureRecognizer
- Zoom — UIPinchGestureRecognizer vs NSMagnificationGestureRecognizer / scrollWheel

## Core Component: TiledScrollView

A `PlatformView` subclass encapsulating the scroll view + STUTiledLayer pattern:

- Internally holds a `PlatformScrollView` and a content view hosting an `STUTiledLayer`
- Exposes: `contentSize`, `drawingBlock`, `imageFormat`
- Forwards: `setNeedsRedraw()`, `setNeedsRedraw(in:)`
- iOS: driven by `UIScrollViewDelegate`
- macOS: driven by `NSClipView` `boundsDidChangeNotification`

## Core Component: CATiledScrollView

Mirror of `TiledScrollView` but using `CATiledLayer` instead:

- Same interface as `TiledScrollView` for drop-in comparison
- Uses `CATiledLayer`'s `draw(in:)` mechanism
- Configured with matching tile sizes for fair comparison

## App Entry Points

- **iOS**: `@main AppDelegate` + `SceneDelegate` (window scene lifecycle)
- **macOS**: `@main AppDelegate` creating `NSWindow` programmatically (no xib)
- Both wrapped with `#if os(iOS)` / `#if os(macOS)` in the same files where possible

## Project Integration

- Added as a new **app target** in the existing `STUTiledLayer.xcodeproj`
- Target name: `Example`
- Framework dependency: links `STUTiledLayer.framework`
- Deployment targets: iOS 15.0+, macOS 12.0+ (higher than the framework's minimums to enable modern Swift features)
