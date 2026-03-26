# STUTiledLayer Example App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a dual-platform (iOS + macOS) Example app demonstrating STUTiledLayer's performance, partial redraw, and comparison with CATiledLayer.

**Architecture:** Pure UIKit/AppKit app using `#if os(iOS)` / `#if os(macOS)` conditional compilation. Five tabs: Grid, Text, Fractal, Redraw, Compare. Core component `TiledScrollView` wraps PlatformScrollView + STUTiledLayer. All drawing logic is platform-agnostic CGContext code.

**Tech Stack:** Swift, UIKit/AppKit, CoreText, CoreGraphics, STUTiledLayer framework

**Spec:** `docs/superpowers/specs/2026-03-26-example-app-design.md`

---

## File Map

| File | Responsibility |
|------|---------------|
| `Example/Utils/PlatformAliases.swift` | Cross-platform type aliases (PlatformView, PlatformScrollView, etc.) |
| `Example/Utils/DemoConstants.swift` | Canvas sizes, cell sizes, color utilities |
| `Example/Views/TiledScrollView.swift` | Scroll view + STUTiledLayer container (core reusable component) |
| `Example/Views/CATiledScrollView.swift` | Mirror of TiledScrollView using CATiledLayer for comparison |
| `Example/AppDelegate.swift` | App lifecycle for both iOS and macOS |
| `Example/SceneDelegate.swift` | iOS window scene lifecycle (`#if os(iOS)` only) |
| `Example/MainTabController.swift` | Tab controller setup — UITabBarController / NSTabViewController |
| `Example/Demos/GridDemoViewController.swift` | Tab 1: colored checkerboard on huge canvas |
| `Example/Demos/TextDemoViewController.swift` | Tab 2: long CoreText rich text rendering |
| `Example/Demos/FractalDemoViewController.swift` | Tab 3: Mandelbrot set with zoom + iteration slider |
| `Example/Demos/RedrawDemoViewController.swift` | Tab 4: tap-to-redraw + auto-updating clock cells |
| `Example/Demos/CompareDemoViewController.swift` | Tab 5: STU vs CATiledLayer side-by-side |
| `Example/Resources/Assets.xcassets` | App icon asset catalog |
| `Example/Resources/Info.plist` | App configuration (auto-generated is fine) |

---

### Task 1: Xcode Project Setup

**Files:**
- Modify: `STUTiledLayer.xcodeproj/project.pbxproj` (via xcodeproj MCP)
- Create: `Example/` directory structure
- Create: `Example/Resources/Assets.xcassets/`

- [ ] **Step 1: Create the Example directory structure**

```bash
mkdir -p Example/Demos Example/Views Example/Utils Example/Resources/Assets.xcassets/AppIcon.appiconset
```

Create `Example/Resources/Assets.xcassets/Contents.json`:
```json
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
```

Create `Example/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`:
```json
{
  "images" : [
    {
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "16x16"
    },
    {
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "16x16"
    },
    {
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "32x32"
    },
    {
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "32x32"
    },
    {
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "128x128"
    },
    {
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "128x128"
    },
    {
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "256x256"
    },
    {
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "256x256"
    },
    {
      "idiom" : "mac",
      "scale" : "1x",
      "size" : "512x512"
    },
    {
      "idiom" : "mac",
      "scale" : "2x",
      "size" : "512x512"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
```

- [ ] **Step 2: Add Example app target via xcodeproj MCP**

Use `mcp__xcodeproj__add_target` to create a new target:
- Target name: `Example`
- Product type: application
- Platform: auto (iOS + macOS)

Use `mcp__xcodeproj__add_synchronized_folder` to link the `Example/` directory to the Example target.

Use `mcp__xcodeproj__add_dependency` to add `STUTiledLayer` framework as a dependency of the `Example` target.

- [ ] **Step 3: Configure Example target build settings**

Use `mcp__xcodeproj__set_build_setting` to set these on the Example target:

| Setting | Value |
|---------|-------|
| `PRODUCT_BUNDLE_IDENTIFIER` | `com.JH.STUTiledLayer.Example` |
| `IPHONEOS_DEPLOYMENT_TARGET` | `15.0` |
| `MACOSX_DEPLOYMENT_TARGET` | `12.0` |
| `SWIFT_VERSION` | `5.0` |
| `SDKROOT` | `auto` |
| `SUPPORTED_PLATFORMS` | `iphoneos iphonesimulator macosx` |
| `CODE_SIGN_STYLE` | `Automatic` |
| `DEVELOPMENT_TEAM` | `D5Q73692VW` |
| `GENERATE_INFOPLIST_FILE` | `YES` |
| `INFOPLIST_KEY_UIApplicationSceneManifest_Generation` | `YES` (for iOS scene support) |
| `INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents` | `YES` |
| `INFOPLIST_KEY_UILaunchScreen_Generation` | `YES` |
| `ASSETCATALOG_COMPILER_APPICON_NAME` | `AppIcon` |
| `LD_RUNPATH_SEARCH_PATHS` | `@executable_path/Frameworks` |

- [ ] **Step 4: Commit**

```bash
git add Example/ STUTiledLayer.xcodeproj/project.pbxproj
git commit -m "feat(example): add Example app target to xcodeproj"
```

---

### Task 2: Foundation Files — PlatformAliases + DemoConstants

**Files:**
- Create: `Example/Utils/PlatformAliases.swift`
- Create: `Example/Utils/DemoConstants.swift`

- [ ] **Step 1: Create PlatformAliases.swift**

```swift
// PlatformAliases.swift

#if os(iOS)
import UIKit
typealias PlatformView = UIView
typealias PlatformViewController = UIViewController
typealias PlatformScrollView = UIScrollView
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
typealias PlatformApplication = UIApplication
#elseif os(macOS)
import AppKit
typealias PlatformView = NSView
typealias PlatformViewController = NSViewController
typealias PlatformScrollView = NSScrollView
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
typealias PlatformApplication = NSApplication
#endif
```

- [ ] **Step 2: Create DemoConstants.swift**

```swift
// DemoConstants.swift

import CoreGraphics

enum DemoConstants {
    // MARK: - Grid Demo
    static let gridCanvasSize = CGSize(width: 10_000, height: 10_000)
    static let gridCellSize: CGFloat = 100

    // MARK: - Text Demo
    static let textCanvasWidth: CGFloat = 375
    static let textCanvasHeight: CGFloat = 50_000
    static let textBodyFontSize: CGFloat = 16
    static let textHeadingFontSize: CGFloat = 24

    // MARK: - Fractal Demo
    static let fractalCanvasSize = CGSize(width: 2000, height: 2000)
    static let fractalDefaultMaxIterations: Int = 100
    static let fractalMinRealComponent: Double = -2.5
    static let fractalMaxRealComponent: Double = 1.0
    static let fractalMinImaginaryComponent: Double = -1.25
    static let fractalMaxImaginaryComponent: Double = 1.25

    // MARK: - Redraw Demo
    static let redrawCanvasSize = CGSize(width: 2000, height: 2000)
    static let redrawCellSize: CGFloat = 200
    static let clockUpdateInterval: TimeInterval = 1.0

    // MARK: - Compare Demo
    static let compareCanvasSize = CGSize(width: 5000, height: 5000)

    // MARK: - Color Utilities

    /// Generates an RGB color from a grid cell's row and column.
    /// Uses a simple hash-based hue rotation for visual variety.
    static func colorForGridCell(row: Int, column: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let hue = CGFloat((row * 67 + column * 37) % 360) / 360.0
        let saturation: CGFloat = 0.7
        let brightness: CGFloat = 0.85
        return hsvToRGB(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// Converts HSV color values to RGB.
    static func hsvToRGB(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let chroma = brightness * saturation
        let hueSegment = hue * 6.0
        let intermediateValue = chroma * (1 - abs(hueSegment.truncatingRemainder(dividingBy: 2) - 1))
        let matchValue = brightness - chroma

        let (redComponent, greenComponent, blueComponent): (CGFloat, CGFloat, CGFloat)
        switch Int(hueSegment) % 6 {
        case 0: (redComponent, greenComponent, blueComponent) = (chroma, intermediateValue, 0)
        case 1: (redComponent, greenComponent, blueComponent) = (intermediateValue, chroma, 0)
        case 2: (redComponent, greenComponent, blueComponent) = (0, chroma, intermediateValue)
        case 3: (redComponent, greenComponent, blueComponent) = (0, intermediateValue, chroma)
        case 4: (redComponent, greenComponent, blueComponent) = (intermediateValue, 0, chroma)
        default: (redComponent, greenComponent, blueComponent) = (chroma, 0, intermediateValue)
        }
        return (red: redComponent + matchValue, green: greenComponent + matchValue, blue: blueComponent + matchValue)
    }

    /// Maps a Mandelbrot iteration count to an RGB color.
    static func colorForFractalIteration(_ iteration: Int, maximumIterations: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        if iteration >= maximumIterations {
            return (red: 0, green: 0, blue: 0)
        }
        let normalizedValue = CGFloat(iteration) / CGFloat(maximumIterations)
        let angle = normalizedValue * .pi * 2
        return (
            red: 0.5 + 0.5 * cos(angle),
            green: 0.5 + 0.5 * cos(angle + .pi * 2 / 3),
            blue: 0.5 + 0.5 * cos(angle + .pi * 4 / 3)
        )
    }
}
```

- [ ] **Step 3: Commit**

```bash
git add Example/Utils/
git commit -m "feat(example): add PlatformAliases and DemoConstants"
```

---

### Task 3: App Shell — AppDelegate, SceneDelegate, MainTabController

**Files:**
- Create: `Example/AppDelegate.swift`
- Create: `Example/SceneDelegate.swift`
- Create: `Example/MainTabController.swift`

- [ ] **Step 1: Create AppDelegate.swift**

```swift
// AppDelegate.swift

import STUTiledLayer

#if os(iOS)
import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

#elseif os(macOS)
import AppKit

@main
class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let tabController = MainTabController()
        let windowFrame = NSRect(x: 0, y: 0, width: 900, height: 700)
        window = NSWindow(
            contentRect: windowFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window?.title = "STUTiledLayer Example"
        window?.contentViewController = tabController
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}
#endif
```

- [ ] **Step 2: Create SceneDelegate.swift**

```swift
// SceneDelegate.swift

#if os(iOS)
import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = MainTabController()
        window.makeKeyAndVisible()
        self.window = window
    }
}
#endif
```

- [ ] **Step 3: Create MainTabController.swift**

This initially uses placeholder view controllers. They will be replaced as each demo is implemented.

```swift
// MainTabController.swift

#if os(iOS)
import UIKit

class MainTabController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        viewControllers = createDemoViewControllers()
    }

    private func createDemoViewControllers() -> [UIViewController] {
        let gridViewController = GridDemoViewController()
        gridViewController.tabBarItem = UITabBarItem(title: "Grid", image: UIImage(systemName: "square.grid.3x3"), tag: 0)

        let textViewController = TextDemoViewController()
        textViewController.tabBarItem = UITabBarItem(title: "Text", image: UIImage(systemName: "doc.text"), tag: 1)

        let fractalViewController = FractalDemoViewController()
        fractalViewController.tabBarItem = UITabBarItem(title: "Fractal", image: UIImage(systemName: "sparkles"), tag: 2)

        let redrawViewController = RedrawDemoViewController()
        redrawViewController.tabBarItem = UITabBarItem(title: "Redraw", image: UIImage(systemName: "arrow.clockwise"), tag: 3)

        let compareViewController = CompareDemoViewController()
        compareViewController.tabBarItem = UITabBarItem(title: "Compare", image: UIImage(systemName: "square.split.2x1"), tag: 4)

        return [gridViewController, textViewController, fractalViewController, redrawViewController, compareViewController]
    }
}

#elseif os(macOS)
import AppKit

class MainTabController: NSTabViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar

        let demoEntries: [(String, String, NSViewController)] = [
            ("Grid", "square.grid.3x3", GridDemoViewController()),
            ("Text", "doc.text", TextDemoViewController()),
            ("Fractal", "sparkles", FractalDemoViewController()),
            ("Redraw", "arrow.clockwise", RedrawDemoViewController()),
            ("Compare", "square.split.2x1", CompareDemoViewController()),
        ]

        for (title, imageName, viewController) in demoEntries {
            let tabItem = NSTabViewItem(viewController: viewController)
            tabItem.label = title
            tabItem.image = NSImage(systemSymbolName: imageName, accessibilityDescription: title)
            addTabViewItem(tabItem)
        }
    }
}
#endif
```

- [ ] **Step 4: Create placeholder demo view controllers**

Create five placeholder files so the app compiles. Each file follows this pattern (shown for Grid; repeat for Text, Fractal, Redraw, Compare):

`Example/Demos/GridDemoViewController.swift`:
```swift
// GridDemoViewController.swift

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class GridDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Grid"
    }
}
```

`Example/Demos/TextDemoViewController.swift`:
```swift
// TextDemoViewController.swift

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class TextDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Text"
    }
}
```

`Example/Demos/FractalDemoViewController.swift`:
```swift
// FractalDemoViewController.swift

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class FractalDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Fractal"
    }
}
```

`Example/Demos/RedrawDemoViewController.swift`:
```swift
// RedrawDemoViewController.swift

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class RedrawDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Redraw"
    }
}
```

`Example/Demos/CompareDemoViewController.swift`:
```swift
// CompareDemoViewController.swift

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class CompareDemoViewController: PlatformViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        title = "Compare"
    }
}
```

- [ ] **Step 5: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED. App launches with 5 empty tabs.

- [ ] **Step 6: Build for macOS**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk macosx -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 7: Commit**

```bash
git add Example/
git commit -m "feat(example): add app shell with 5 placeholder tabs"
```

---

### Task 4: TiledScrollView — Core Reusable Component

**Files:**
- Create: `Example/Views/TiledScrollView.swift`

This is the key component used by Grid, Text, Fractal, and Redraw demos. It wraps a PlatformScrollView and an STUTiledLayer sublayer inside a content view.

- [ ] **Step 1: Create TiledScrollView.swift**

```swift
// TiledScrollView.swift

import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class TiledScrollView: PlatformView {
    let tiledLayer = STUTiledLayer()

    #if os(iOS)
    let scrollView = UIScrollView()
    private let contentView = UIView()
    #elseif os(macOS)
    let scrollView = NSScrollView()
    private let contentView = FlippedView()
    #endif

    var canvasSize: CGSize = .zero {
        didSet { updateContentLayout() }
    }

    var drawingBlock: STUTileDrawingBlock? {
        get { tiledLayer.drawingBlock }
        set { tiledLayer.drawingBlock = newValue }
    }

    var imageFormat: STUCGImageFormat.Predefined {
        get { tiledLayer.imageFormat }
        set { tiledLayer.imageFormat = newValue }
    }

    func redraw() {
        tiledLayer.setNeedsRedraw()
    }

    func redrawRect(_ rect: CGRect) {
        tiledLayer.setNeedsRedraw(inRect: rect)
    }

    // MARK: - Initialization

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    // MARK: - Setup

    private func setupViews() {
        #if os(iOS)
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(scrollView)

        scrollView.addSubview(contentView)
        contentView.layer.addSublayer(tiledLayer)
        #elseif os(macOS)
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.allowsMagnification = true
        addSubview(scrollView)

        contentView.wantsLayer = true
        contentView.layer?.addSublayer(tiledLayer)
        scrollView.documentView = contentView
        #endif
    }

    private func updateContentLayout() {
        contentView.frame = CGRect(origin: .zero, size: canvasSize)
        tiledLayer.frame = CGRect(origin: .zero, size: canvasSize)
        updateContentsScale()

        #if os(iOS)
        scrollView.contentSize = canvasSize
        #endif
    }

    private func updateContentsScale() {
        #if os(iOS)
        let scale = window?.screen.scale ?? UIScreen.main.scale
        #elseif os(macOS)
        let scale = window?.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        #endif
        tiledLayer.contentsScale = scale
    }

    #if os(iOS)
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            updateContentsScale()
        }
    }
    #elseif os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            updateContentsScale()
        }
    }
    #endif

    /// Converts a point in the scroll view's visible coordinate space
    /// to the tiled layer's coordinate space.
    func convertPointToCanvas(_ point: CGPoint) -> CGPoint {
        #if os(iOS)
        let scrollOffset = scrollView.contentOffset
        return CGPoint(x: point.x + scrollOffset.x, y: point.y + scrollOffset.y)
        #elseif os(macOS)
        return contentView.convert(point, from: scrollView.contentView)
        #endif
    }
}

#if os(macOS)
/// NSView subclass with a flipped coordinate system to match iOS conventions.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
#endif
```

- [ ] **Step 2: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git add Example/Views/TiledScrollView.swift
git commit -m "feat(example): add TiledScrollView core component"
```

---

### Task 5: Grid Demo

**Files:**
- Modify: `Example/Demos/GridDemoViewController.swift`

Renders a 10,000 x 10,000 pt canvas filled with colored grid cells. Each cell shows its row/column coordinate.

- [ ] **Step 1: Implement GridDemoViewController**

Replace the placeholder with the full implementation:

```swift
// GridDemoViewController.swift

import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class GridDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Grid"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tiledScrollView)
        #elseif os(macOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.width, .height]
        view.addSubview(tiledScrollView)
        #endif

        tiledScrollView.canvasSize = DemoConstants.gridCanvasSize
        tiledScrollView.drawingBlock = { context, rect, _ in
            GridDemoViewController.drawGrid(in: context, rect: rect)
        }
    }

    private static func drawGrid(in context: CGContext, rect: CGRect) {
        let cellSize = DemoConstants.gridCellSize

        let startColumn = max(0, Int(floor(rect.minX / cellSize)))
        let endColumn = Int(ceil(rect.maxX / cellSize))
        let startRow = max(0, Int(floor(rect.minY / cellSize)))
        let endRow = Int(ceil(rect.maxY / cellSize))

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center

        for row in startRow..<endRow {
            for column in startColumn..<endColumn {
                let cellRect = CGRect(
                    x: CGFloat(column) * cellSize,
                    y: CGFloat(row) * cellSize,
                    width: cellSize,
                    height: cellSize
                )

                // Fill cell with color
                let color = DemoConstants.colorForGridCell(row: row, column: column)
                context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
                context.fill(cellRect)

                // Draw cell border
                context.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.3)
                context.setLineWidth(0.5)
                context.stroke(cellRect)

                // Draw coordinate label
                let label = "(\(row),\(column))" as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: PlatformFont.systemFont(ofSize: 12),
                    .foregroundColor: PlatformColor.white,
                    .paragraphStyle: paragraphStyle,
                ]
                let labelSize = label.size(withAttributes: attributes)
                let labelRect = CGRect(
                    x: cellRect.midX - labelSize.width / 2,
                    y: cellRect.midY - labelSize.height / 2,
                    width: labelSize.width,
                    height: labelSize.height
                )

                #if os(iOS)
                UIGraphicsPushContext(context)
                label.draw(in: labelRect, withAttributes: attributes)
                UIGraphicsPopContext()
                #elseif os(macOS)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
                label.draw(in: labelRect, withAttributes: attributes)
                NSGraphicsContext.restoreGraphicsState()
                #endif
            }
        }
    }
}
```

- [ ] **Step 2: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git add Example/Demos/GridDemoViewController.swift
git commit -m "feat(example): implement Grid demo tab"
```

---

### Task 6: Text Demo

**Files:**
- Modify: `Example/Demos/TextDemoViewController.swift`

Renders a very long rich-text article using CoreText with chapter headings and body paragraphs.

- [ ] **Step 1: Implement TextDemoViewController**

```swift
// TextDemoViewController.swift

import STUTiledLayer
import CoreText
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class TextDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()
    private var attributedContent: NSAttributedString?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Text"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tiledScrollView)
        #elseif os(macOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.width, .height]
        view.addSubview(tiledScrollView)
        #endif

        let content = TextDemoViewController.generateLongAttributedString()
        attributedContent = content

        // Compute the actual text height using CoreText framesetter
        let framesetter = CTFramesetterCreateWithAttributedString(content)
        let constraintSize = CGSize(width: DemoConstants.textCanvasWidth - 32, height: .greatestFiniteMagnitude)
        let textSize = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(location: 0, length: 0), nil, constraintSize, nil)
        let canvasHeight = max(textSize.height + 64, DemoConstants.textCanvasHeight)

        tiledScrollView.canvasSize = CGSize(width: DemoConstants.textCanvasWidth, height: canvasHeight)

        let capturedContent = content
        tiledScrollView.drawingBlock = { context, rect, _ in
            TextDemoViewController.drawText(capturedContent, in: context, canvasWidth: DemoConstants.textCanvasWidth, canvasHeight: canvasHeight)
        }
    }

    // MARK: - Text Generation

    private static func generateLongAttributedString() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let bodyParagraphStyle = NSMutableParagraphStyle()
        bodyParagraphStyle.lineSpacing = 4
        bodyParagraphStyle.paragraphSpacing = 12

        let headingParagraphStyle = NSMutableParagraphStyle()
        headingParagraphStyle.paragraphSpacingBefore = 24
        headingParagraphStyle.paragraphSpacing = 8

        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: PlatformFont.boldSystemFont(ofSize: DemoConstants.textHeadingFontSize),
            .foregroundColor: PlatformColor.label,
            .paragraphStyle: headingParagraphStyle,
        ]

        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: PlatformFont.systemFont(ofSize: DemoConstants.textBodyFontSize),
            .foregroundColor: PlatformColor.label,
            .paragraphStyle: bodyParagraphStyle,
        ]

        let loremIpsumParagraphs = [
            "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.",
            "Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum.",
            "Sed ut perspiciatis unde omnis iste natus error sit voluptatem accusantium doloremque laudantium, totam rem aperiam, eaque ipsa quae ab illo inventore veritatis et quasi architecto beatae vitae dicta sunt explicabo.",
            "Nemo enim ipsam voluptatem quia voluptas sit aspernatur aut odit aut fugit, sed quia consequuntur magni dolores eos qui ratione voluptatem sequi nesciunt.",
            "At vero eos et accusamus et iusto odio dignissimos ducimus qui blanditiis praesentium voluptatum deleniti atque corrupti quos dolores et quas molestias excepturi sint occaecati cupiditate non provident.",
        ]

        // Generate enough chapters to fill ~50,000 pt of text
        for chapterIndex in 1...80 {
            let heading = NSAttributedString(string: "Chapter \(chapterIndex)\n", attributes: headingAttributes)
            result.append(heading)

            for paragraphIndex in 0..<loremIpsumParagraphs.count {
                let paragraphText = loremIpsumParagraphs[paragraphIndex]
                let body = NSAttributedString(string: paragraphText + "\n\n", attributes: bodyAttributes)
                result.append(body)
            }
        }

        return result
    }

    // MARK: - Drawing

    private static func drawText(_ attributedString: NSAttributedString, in context: CGContext, canvasWidth: CGFloat, canvasHeight: CGFloat) {
        let margin: CGFloat = 16
        let textWidth = canvasWidth - margin * 2

        // Fill background
        context.setFillColor(PlatformColor.systemBackground.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))

        // CoreText draws with a bottom-left origin, but STUTiledLayer provides a top-left context on iOS.
        // We need to flip for CoreText.
        context.saveGState()
        context.translateBy(x: margin, y: canvasHeight)
        context.scaleBy(x: 1, y: -1)

        let framesetter = CTFramesetterCreateWithAttributedString(attributedString)
        let framePath = CGPath(rect: CGRect(x: 0, y: 0, width: textWidth, height: canvasHeight - margin * 2), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), framePath, nil)
        CTFrameDraw(frame, context)

        context.restoreGState()
    }
}
```

- [ ] **Step 2: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git add Example/Demos/TextDemoViewController.swift
git commit -m "feat(example): implement Text demo tab with CoreText"
```

---

### Task 7: Fractal Demo

**Files:**
- Modify: `Example/Demos/FractalDemoViewController.swift`

Renders a Mandelbrot set with pinch-to-zoom (iOS) / magnification (macOS) and an iteration count slider.

- [ ] **Step 1: Implement FractalDemoViewController**

```swift
// FractalDemoViewController.swift

import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class FractalDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()
    private var maximumIterations: Int = DemoConstants.fractalDefaultMaxIterations

    #if os(iOS)
    private let iterationSlider = UISlider()
    private let iterationLabel = UILabel()
    #elseif os(macOS)
    private let iterationSlider = NSSlider()
    private let iterationLabel = NSTextField(labelWithString: "")
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Fractal"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif

        setupTiledScrollView()
        setupControlPanel()
        updateDrawingBlock()
    }

    // MARK: - Setup

    private func setupTiledScrollView() {
        #if os(iOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tiledScrollView)

        tiledScrollView.scrollView.minimumZoomScale = 0.5
        tiledScrollView.scrollView.maximumZoomScale = 10.0
        tiledScrollView.scrollView.delegate = self
        #elseif os(macOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.width, .height]
        view.addSubview(tiledScrollView)

        tiledScrollView.scrollView.minMagnification = 0.5
        tiledScrollView.scrollView.maxMagnification = 10.0
        #endif

        tiledScrollView.canvasSize = DemoConstants.fractalCanvasSize
    }

    private func setupControlPanel() {
        #if os(iOS)
        let controlPanel = UIView()
        controlPanel.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.9)
        controlPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlPanel)

        iterationLabel.text = "Iterations: \(maximumIterations)"
        iterationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        iterationLabel.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationLabel)

        iterationSlider.minimumValue = 10
        iterationSlider.maximumValue = 500
        iterationSlider.value = Float(maximumIterations)
        iterationSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        iterationSlider.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationSlider)

        NSLayoutConstraint.activate([
            controlPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlPanel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            controlPanel.heightAnchor.constraint(equalToConstant: 50),
            iterationLabel.leadingAnchor.constraint(equalTo: controlPanel.leadingAnchor, constant: 16),
            iterationLabel.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
            iterationSlider.leadingAnchor.constraint(equalTo: iterationLabel.trailingAnchor, constant: 12),
            iterationSlider.trailingAnchor.constraint(equalTo: controlPanel.trailingAnchor, constant: -16),
            iterationSlider.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
        ])
        #elseif os(macOS)
        let controlPanel = NSView()
        controlPanel.wantsLayer = true
        controlPanel.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        controlPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlPanel)

        iterationLabel.stringValue = "Iterations: \(maximumIterations)"
        iterationLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        iterationLabel.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationLabel)

        iterationSlider.minValue = 10
        iterationSlider.maxValue = 500
        iterationSlider.doubleValue = Double(maximumIterations)
        iterationSlider.target = self
        iterationSlider.action = #selector(sliderValueChanged)
        iterationSlider.isContinuous = true
        iterationSlider.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationSlider)

        NSLayoutConstraint.activate([
            controlPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controlPanel.heightAnchor.constraint(equalToConstant: 44),
            iterationLabel.leadingAnchor.constraint(equalTo: controlPanel.leadingAnchor, constant: 16),
            iterationLabel.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
            iterationSlider.leadingAnchor.constraint(equalTo: iterationLabel.trailingAnchor, constant: 12),
            iterationSlider.trailingAnchor.constraint(equalTo: controlPanel.trailingAnchor, constant: -16),
            iterationSlider.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
        ])
        #endif
    }

    // MARK: - Drawing

    private func updateDrawingBlock() {
        let currentMaxIterations = maximumIterations
        let canvasSize = DemoConstants.fractalCanvasSize
        let realMin = DemoConstants.fractalMinRealComponent
        let realMax = DemoConstants.fractalMaxRealComponent
        let imaginaryMin = DemoConstants.fractalMinImaginaryComponent
        let imaginaryMax = DemoConstants.fractalMaxImaginaryComponent

        tiledScrollView.drawingBlock = { context, rect, _ in
            FractalDemoViewController.drawMandelbrot(
                in: context,
                rect: rect,
                canvasSize: canvasSize,
                realRange: realMin...realMax,
                imaginaryRange: imaginaryMin...imaginaryMax,
                maximumIterations: currentMaxIterations
            )
        }
    }

    private static func drawMandelbrot(
        in context: CGContext,
        rect: CGRect,
        canvasSize: CGSize,
        realRange: ClosedRange<Double>,
        imaginaryRange: ClosedRange<Double>,
        maximumIterations: Int
    ) {
        let pixelSize: CGFloat = 2.0  // Draw every 2 points for performance

        let startX = Int(floor(rect.minX / pixelSize))
        let endX = Int(ceil(rect.maxX / pixelSize))
        let startY = Int(floor(rect.minY / pixelSize))
        let endY = Int(ceil(rect.maxY / pixelSize))

        let realSpan = realRange.upperBound - realRange.lowerBound
        let imaginarySpan = imaginaryRange.upperBound - imaginaryRange.lowerBound

        for pixelY in startY..<endY {
            for pixelX in startX..<endX {
                let realComponent = realRange.lowerBound + Double(pixelX) * pixelSize / Double(canvasSize.width) * realSpan
                let imaginaryComponent = imaginaryRange.lowerBound + Double(pixelY) * pixelSize / Double(canvasSize.height) * imaginarySpan

                let iteration = mandelbrotIterations(
                    realComponent: realComponent,
                    imaginaryComponent: imaginaryComponent,
                    maximumIterations: maximumIterations
                )

                let color = DemoConstants.colorForFractalIteration(iteration, maximumIterations: maximumIterations)
                context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
                context.fill(CGRect(
                    x: CGFloat(pixelX) * pixelSize,
                    y: CGFloat(pixelY) * pixelSize,
                    width: pixelSize,
                    height: pixelSize
                ))
            }
        }
    }

    private static func mandelbrotIterations(
        realComponent: Double,
        imaginaryComponent: Double,
        maximumIterations: Int
    ) -> Int {
        var zReal: Double = 0
        var zImaginary: Double = 0
        var iteration = 0
        while iteration < maximumIterations {
            let zRealSquared = zReal * zReal
            let zImaginarySquared = zImaginary * zImaginary
            if zRealSquared + zImaginarySquared > 4 { break }
            zImaginary = 2 * zReal * zImaginary + imaginaryComponent
            zReal = zRealSquared - zImaginarySquared + realComponent
            iteration += 1
        }
        return iteration
    }

    // MARK: - Actions

    @objc private func sliderValueChanged() {
        #if os(iOS)
        maximumIterations = Int(iterationSlider.value)
        iterationLabel.text = "Iterations: \(maximumIterations)"
        #elseif os(macOS)
        maximumIterations = Int(iterationSlider.doubleValue)
        iterationLabel.stringValue = "Iterations: \(maximumIterations)"
        #endif
        updateDrawingBlock()
        tiledScrollView.redraw()
    }
}

#if os(iOS)
extension FractalDemoViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return scrollView.subviews.first
    }
}
#endif
```

- [ ] **Step 2: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git add Example/Demos/FractalDemoViewController.swift
git commit -m "feat(example): implement Fractal demo tab with Mandelbrot set"
```

---

### Task 8: Redraw Demo

**Files:**
- Modify: `Example/Demos/RedrawDemoViewController.swift`

Demonstrates `setNeedsRedrawInRect:` with tap interaction and auto-updating clock cells.

- [ ] **Step 1: Implement RedrawDemoViewController**

```swift
// RedrawDemoViewController.swift

import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class RedrawDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()

    // State per cell: tap count and redraw count
    // Key: "row,column" string
    private var tapCountsByCell: [String: Int] = [:]
    private var redrawCountsByCell: [String: Int] = [:]

    // Clock cell positions (row, column)
    private let clockCellPositions: [(row: Int, column: Int)] = [
        (row: 1, column: 1),
        (row: 3, column: 4),
        (row: 6, column: 2),
        (row: 8, column: 7),
    ]

    private var clockTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Redraw"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tiledScrollView)
        #elseif os(macOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.width, .height]
        view.addSubview(tiledScrollView)
        #endif

        tiledScrollView.canvasSize = DemoConstants.redrawCanvasSize
        setupDrawingBlock()
        setupTapGesture()
        startClockTimer()
    }

    deinit {
        clockTimer?.invalidate()
    }

    // MARK: - Drawing

    private func setupDrawingBlock() {
        tiledScrollView.drawingBlock = { [weak self] context, rect, _ in
            self?.drawCells(in: context, rect: rect)
        }
    }

    private func drawCells(in context: CGContext, rect: CGRect) {
        let cellSize = DemoConstants.redrawCellSize
        let startColumn = max(0, Int(floor(rect.minX / cellSize)))
        let endColumn = Int(ceil(rect.maxX / cellSize))
        let startRow = max(0, Int(floor(rect.minY / cellSize)))
        let endRow = Int(ceil(rect.maxY / cellSize))

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "HH:mm:ss"

        for row in startRow..<endRow {
            for column in startColumn..<endColumn {
                let cellKey = "\(row),\(column)"
                let cellRect = CGRect(
                    x: CGFloat(column) * cellSize,
                    y: CGFloat(row) * cellSize,
                    width: cellSize,
                    height: cellSize
                )

                // Increment redraw count
                let currentRedrawCount = (redrawCountsByCell[cellKey] ?? 0) + 1
                redrawCountsByCell[cellKey] = currentRedrawCount

                let tapCount = tapCountsByCell[cellKey] ?? 0
                let isClockCell = clockCellPositions.contains { $0.row == row && $0.column == column }

                // Choose background color
                if tapCount > 0 {
                    // Tapped cells: warm color based on tap count
                    let intensity = min(CGFloat(tapCount) * 0.15, 1.0)
                    context.setFillColor(red: 0.9, green: 0.3 * (1 - intensity), blue: 0.2 * (1 - intensity), alpha: 1)
                } else if isClockCell {
                    // Clock cells: blue tint
                    context.setFillColor(red: 0.15, green: 0.25, blue: 0.45, alpha: 1)
                } else {
                    // Default: dark gray
                    context.setFillColor(red: 0.18, green: 0.18, blue: 0.20, alpha: 1)
                }
                context.fill(cellRect)

                // Draw border
                context.setStrokeColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)
                context.setLineWidth(1)
                context.stroke(cellRect)

                // Draw text content
                var lines: [String] = []
                if isClockCell {
                    lines.append(dateFormatter.string(from: Date()))
                }
                if tapCount > 0 {
                    lines.append("Taps: \(tapCount)")
                }
                lines.append("Redraws: \(currentRedrawCount)")
                lines.append("(\(row),\(column))")

                let text = lines.joined(separator: "\n") as NSString
                let paragraphStyle = NSMutableParagraphStyle()
                paragraphStyle.alignment = .center
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: PlatformFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
                    .foregroundColor: PlatformColor.white,
                    .paragraphStyle: paragraphStyle,
                ]
                let textSize = text.boundingRect(
                    with: CGSize(width: cellSize - 16, height: cellSize - 16),
                    options: [.usesLineFragmentOrigin],
                    attributes: attributes,
                    context: nil
                ).size
                let textRect = CGRect(
                    x: cellRect.midX - textSize.width / 2,
                    y: cellRect.midY - textSize.height / 2,
                    width: textSize.width,
                    height: textSize.height
                )

                #if os(iOS)
                UIGraphicsPushContext(context)
                text.draw(in: textRect, withAttributes: attributes)
                UIGraphicsPopContext()
                #elseif os(macOS)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
                text.draw(in: textRect, withAttributes: attributes)
                NSGraphicsContext.restoreGraphicsState()
                #endif
            }
        }
    }

    // MARK: - Tap Interaction

    private func setupTapGesture() {
        #if os(iOS)
        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tiledScrollView.scrollView.addGestureRecognizer(tapRecognizer)
        #elseif os(macOS)
        let clickRecognizer = NSClickGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tiledScrollView.scrollView.addGestureRecognizer(clickRecognizer)
        #endif
    }

    #if os(iOS)
    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let locationInScrollView = recognizer.location(in: tiledScrollView.scrollView)
        let canvasPoint = tiledScrollView.convertPointToCanvas(locationInScrollView)
        handleTapAtCanvasPoint(canvasPoint)
    }
    #elseif os(macOS)
    @objc private func handleTap(_ recognizer: NSClickGestureRecognizer) {
        let locationInScrollView = recognizer.location(in: tiledScrollView.scrollView.documentView)
        handleTapAtCanvasPoint(locationInScrollView)
    }
    #endif

    private func handleTapAtCanvasPoint(_ point: CGPoint) {
        let cellSize = DemoConstants.redrawCellSize
        let column = Int(floor(point.x / cellSize))
        let row = Int(floor(point.y / cellSize))
        let cellKey = "\(row),\(column)"

        tapCountsByCell[cellKey] = (tapCountsByCell[cellKey] ?? 0) + 1

        let cellRect = CGRect(
            x: CGFloat(column) * cellSize,
            y: CGFloat(row) * cellSize,
            width: cellSize,
            height: cellSize
        )
        tiledScrollView.redrawRect(cellRect)
    }

    // MARK: - Clock Timer

    private func startClockTimer() {
        clockTimer = Timer.scheduledTimer(withTimeInterval: DemoConstants.clockUpdateInterval, repeats: true) { [weak self] _ in
            self?.updateClockCells()
        }
    }

    private func updateClockCells() {
        let cellSize = DemoConstants.redrawCellSize
        for position in clockCellPositions {
            let cellRect = CGRect(
                x: CGFloat(position.column) * cellSize,
                y: CGFloat(position.row) * cellSize,
                width: cellSize,
                height: cellSize
            )
            tiledScrollView.redrawRect(cellRect)
        }
    }
}
```

- [ ] **Step 2: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git add Example/Demos/RedrawDemoViewController.swift
git commit -m "feat(example): implement Redraw demo with tap + clock"
```

---

### Task 9: CATiledScrollView + Compare Demo

**Files:**
- Create: `Example/Views/CATiledScrollView.swift`
- Modify: `Example/Demos/CompareDemoViewController.swift`

- [ ] **Step 1: Create CATiledScrollView.swift**

This mirrors TiledScrollView's interface but uses CATiledLayer. The content view overrides `draw(_:)` (iOS) / `draw(_:in:)` to invoke the CATiledLayer delegate drawing.

```swift
// CATiledScrollView.swift

import QuartzCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class CATiledScrollView: PlatformView {

    #if os(iOS)
    let scrollView = UIScrollView()
    private let contentView = CATiledContentView()
    #elseif os(macOS)
    let scrollView = NSScrollView()
    private let contentView = CATiledContentViewMac()
    #endif

    typealias DrawingBlock = (CGContext, CGRect) -> Void

    var drawingBlock: DrawingBlock? {
        didSet { contentView.drawingBlock = drawingBlock }
    }

    var canvasSize: CGSize = .zero {
        didSet { updateContentLayout() }
    }

    // MARK: - Initialization

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    // MARK: - Setup

    private func setupViews() {
        #if os(iOS)
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(scrollView)
        scrollView.addSubview(contentView)
        #elseif os(macOS)
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        addSubview(scrollView)
        scrollView.documentView = contentView
        #endif
    }

    private func updateContentLayout() {
        contentView.frame = CGRect(origin: .zero, size: canvasSize)

        #if os(iOS)
        scrollView.contentSize = canvasSize
        let scale = window?.screen.scale ?? UIScreen.main.scale
        (contentView.layer as? CATiledLayer)?.contentsScale = scale
        #elseif os(macOS)
        let scale = window?.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        contentView.layer?.contentsScale = scale
        #endif
    }

    func redraw() {
        contentView.setNeedsDisplay(contentView.bounds)
    }
}

// MARK: - iOS CATiledLayer Content View

#if os(iOS)
class CATiledContentView: UIView {
    var drawingBlock: CATiledScrollView.DrawingBlock?

    override class var layerClass: AnyClass { CATiledLayer.self }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        drawingBlock?(context, rect)
    }
}
#endif

// MARK: - macOS CATiledLayer Content View

#if os(macOS)
class CATiledContentViewMac: FlippedView, CALayerDelegate {
    var drawingBlock: CATiledScrollView.DrawingBlock?

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func makeBackingLayer() -> CALayer {
        let tiledLayer = CATiledLayer()
        tiledLayer.delegate = self
        return tiledLayer
    }

    func draw(_ layer: CALayer, in context: CGContext) {
        let rect = context.boundingBoxOfClipPath
        drawingBlock?(context, rect)
    }

    func setNeedsDisplay(_ rect: CGRect) {
        layer?.setNeedsDisplay(rect)
    }
}
#endif
```

- [ ] **Step 2: Implement CompareDemoViewController**

```swift
// CompareDemoViewController.swift

import STUTiledLayer
import QuartzCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class CompareDemoViewController: PlatformViewController {
    private let stuScrollView = TiledScrollView()
    private let catScrollView = CATiledScrollView()

    #if os(iOS)
    private let stuLabel = UILabel()
    private let catLabel = UILabel()
    private let statsLabel = UILabel()
    #elseif os(macOS)
    private let stuLabel = NSTextField(labelWithString: "")
    private let catLabel = NSTextField(labelWithString: "")
    private let statsLabel = NSTextField(labelWithString: "")
    #endif

    private var isSyncingScroll = false
    private var stuFirstFrameTime: CFTimeInterval = 0
    private var catFirstFrameTime: CFTimeInterval = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Compare"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif

        setupLayout()
        setupDrawingBlocks()
        setupScrollSync()
        measureFirstFrameTime()
    }

    // MARK: - Layout

    private func setupLayout() {
        #if os(iOS)
        // Header labels
        stuLabel.text = "STUTiledLayer"
        stuLabel.textAlignment = .center
        stuLabel.font = UIFont.boldSystemFont(ofSize: 14)
        stuLabel.textColor = .systemGreen
        stuLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stuLabel)

        catLabel.text = "CATiledLayer"
        catLabel.textAlignment = .center
        catLabel.font = UIFont.boldSystemFont(ofSize: 14)
        catLabel.textColor = .systemRed
        catLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catLabel)

        stuScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stuScrollView)

        catScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catScrollView)

        statsLabel.text = "Measuring..."
        statsLabel.textAlignment = .center
        statsLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        statsLabel.textColor = .secondaryLabel
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statsLabel)

        NSLayoutConstraint.activate([
            stuLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            stuLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stuLabel.trailingAnchor.constraint(equalTo: view.centerXAnchor),

            catLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            catLabel.leadingAnchor.constraint(equalTo: view.centerXAnchor),
            catLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stuScrollView.topAnchor.constraint(equalTo: stuLabel.bottomAnchor, constant: 4),
            stuScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stuScrollView.trailingAnchor.constraint(equalTo: view.centerXAnchor, constant: -1),
            stuScrollView.bottomAnchor.constraint(equalTo: statsLabel.topAnchor, constant: -4),

            catScrollView.topAnchor.constraint(equalTo: catLabel.bottomAnchor, constant: 4),
            catScrollView.leadingAnchor.constraint(equalTo: view.centerXAnchor, constant: 1),
            catScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            catScrollView.bottomAnchor.constraint(equalTo: statsLabel.topAnchor, constant: -4),

            statsLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statsLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statsLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            statsLabel.heightAnchor.constraint(equalToConstant: 30),
        ])

        #elseif os(macOS)
        stuLabel.stringValue = "STUTiledLayer"
        stuLabel.alignment = .center
        stuLabel.font = NSFont.boldSystemFont(ofSize: 14)
        stuLabel.textColor = .systemGreen
        stuLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stuLabel)

        catLabel.stringValue = "CATiledLayer"
        catLabel.alignment = .center
        catLabel.font = NSFont.boldSystemFont(ofSize: 14)
        catLabel.textColor = .systemRed
        catLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catLabel)

        stuScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stuScrollView)

        catScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(catScrollView)

        statsLabel.stringValue = "Measuring..."
        statsLabel.alignment = .center
        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        statsLabel.textColor = .secondaryLabelColor
        statsLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statsLabel)

        NSLayoutConstraint.activate([
            stuLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            stuLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stuLabel.trailingAnchor.constraint(equalTo: view.centerXAnchor),

            catLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            catLabel.leadingAnchor.constraint(equalTo: view.centerXAnchor),
            catLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stuScrollView.topAnchor.constraint(equalTo: stuLabel.bottomAnchor, constant: 4),
            stuScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stuScrollView.trailingAnchor.constraint(equalTo: view.centerXAnchor, constant: -1),
            stuScrollView.bottomAnchor.constraint(equalTo: statsLabel.topAnchor, constant: -4),

            catScrollView.topAnchor.constraint(equalTo: catLabel.bottomAnchor, constant: 4),
            catScrollView.leadingAnchor.constraint(equalTo: view.centerXAnchor, constant: 1),
            catScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            catScrollView.bottomAnchor.constraint(equalTo: statsLabel.topAnchor, constant: -4),

            statsLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statsLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statsLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            statsLabel.heightAnchor.constraint(equalToConstant: 24),
        ])
        #endif
    }

    // MARK: - Drawing

    private func setupDrawingBlocks() {
        let canvasSize = DemoConstants.compareCanvasSize
        stuScrollView.canvasSize = canvasSize
        catScrollView.canvasSize = canvasSize

        // Shared drawing logic — colored grid with coordinates
        let drawContent: (CGContext, CGRect) -> Void = { context, rect in
            let cellSize: CGFloat = 150
            let startColumn = max(0, Int(floor(rect.minX / cellSize)))
            let endColumn = Int(ceil(rect.maxX / cellSize))
            let startRow = max(0, Int(floor(rect.minY / cellSize)))
            let endRow = Int(ceil(rect.maxY / cellSize))

            for row in startRow..<endRow {
                for column in startColumn..<endColumn {
                    let cellRect = CGRect(
                        x: CGFloat(column) * cellSize,
                        y: CGFloat(row) * cellSize,
                        width: cellSize,
                        height: cellSize
                    )
                    let color = DemoConstants.colorForGridCell(row: row, column: column)
                    context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
                    context.fill(cellRect)

                    context.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.3)
                    context.setLineWidth(0.5)
                    context.stroke(cellRect)
                }
            }
        }

        stuScrollView.drawingBlock = { context, rect, _ in
            drawContent(context, rect)
        }

        catScrollView.drawingBlock = { context, rect in
            drawContent(context, rect)
        }
    }

    // MARK: - Scroll Sync

    private func setupScrollSync() {
        #if os(iOS)
        stuScrollView.scrollView.delegate = self
        catScrollView.scrollView.delegate = self
        #elseif os(macOS)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(stuScrollViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: stuScrollView.scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(catScrollViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: catScrollView.scrollView.contentView
        )
        stuScrollView.scrollView.contentView.postsBoundsChangedNotifications = true
        catScrollView.scrollView.contentView.postsBoundsChangedNotifications = true
        #endif
    }

    #if os(macOS)
    @objc private func stuScrollViewDidScroll(_ notification: Notification) {
        guard !isSyncingScroll else { return }
        isSyncingScroll = true
        let origin = stuScrollView.scrollView.contentView.bounds.origin
        catScrollView.scrollView.contentView.scroll(to: origin)
        catScrollView.scrollView.reflectScrolledClipView(catScrollView.scrollView.contentView)
        isSyncingScroll = false
    }

    @objc private func catScrollViewDidScroll(_ notification: Notification) {
        guard !isSyncingScroll else { return }
        isSyncingScroll = true
        let origin = catScrollView.scrollView.contentView.bounds.origin
        stuScrollView.scrollView.contentView.scroll(to: origin)
        stuScrollView.scrollView.reflectScrolledClipView(stuScrollView.scrollView.contentView)
        isSyncingScroll = false
    }
    #endif

    // MARK: - First Frame Timing

    private func measureFirstFrameTime() {
        // Measure on next run loop after layout
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let stuStart = CACurrentMediaTime()
            self.stuScrollView.tiledLayer.setNeedsRedraw()
            self.stuScrollView.tiledLayer.layoutIfNeeded()
            self.stuFirstFrameTime = CACurrentMediaTime() - stuStart

            let catStart = CACurrentMediaTime()
            self.catScrollView.redraw()
            self.catFirstFrameTime = CACurrentMediaTime() - catStart

            self.updateStatsLabel()
        }
    }

    private func updateStatsLabel() {
        let stuTimeMilliseconds = stuFirstFrameTime * 1000
        let catTimeMilliseconds = catFirstFrameTime * 1000
        let statsText = String(format: "STU first frame: %.1f ms  |  CATiledLayer first frame: %.1f ms", stuTimeMilliseconds, catTimeMilliseconds)
        #if os(iOS)
        statsLabel.text = statsText
        #elseif os(macOS)
        statsLabel.stringValue = statsText
        #endif
    }
}

#if os(iOS)
extension CompareDemoViewController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isSyncingScroll else { return }
        isSyncingScroll = true
        let offset = scrollView.contentOffset
        if scrollView === stuScrollView.scrollView {
            catScrollView.scrollView.contentOffset = offset
        } else if scrollView === catScrollView.scrollView {
            stuScrollView.scrollView.contentOffset = offset
        }
        isSyncingScroll = false
    }
}
#endif
```

- [ ] **Step 3: Build for iOS Simulator**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 4: Build for macOS**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk macosx -configuration Debug build 2>&1 | xcsift
```

Expected: BUILD SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git add Example/Views/CATiledScrollView.swift Example/Demos/CompareDemoViewController.swift
git commit -m "feat(example): implement Compare demo with STU vs CATiledLayer"
```

---

### Task 10: Final Verification and Polish

- [ ] **Step 1: Build and run on iOS Simulator**

Build the Example scheme for iOS Simulator and launch it to verify all 5 tabs work:

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 16' -configuration Debug build 2>&1 | xcsift
```

Verify each tab:
1. Grid: Scrollable colored checkerboard with coordinates
2. Text: Scrollable long text with chapter headings
3. Fractal: Mandelbrot renders, slider changes iteration count
4. Redraw: Tap changes cell color, clock cells auto-update
5. Compare: Side-by-side scroll, STU shows content immediately vs CATiledLayer flicker

- [ ] **Step 2: Build and run on macOS**

```bash
xcodebuild -project STUTiledLayer.xcodeproj -scheme Example -sdk macosx -configuration Debug build 2>&1 | xcsift
```

Verify same 5 tabs work on macOS.

- [ ] **Step 3: Fix any build warnings**

Check the build output for warnings. Fix any Swift warnings (unused variables, deprecation, etc.).

- [ ] **Step 4: Final commit**

```bash
git add -A
git commit -m "feat(example): complete Example app with all 5 demo tabs"
```

---

## Notes for Implementer

1. **STUTiledLayer Swift API**: The ObjC method `setNeedsRedrawInRect:` is imported as `setNeedsRedraw(inRect:)` in Swift. If the compiler complains, try `setNeedsRedrawInRect(_:)` instead — the exact Swift name depends on the module's API notes. Check autocomplete.

2. **STUCancellationFlag**: The `_Atomic(bool)` inside this struct has limited Swift interop. The drawing blocks in this example ignore the cancellation flag parameter (using `_`). This is fine for demo purposes.

3. **macOS coordinate system**: `FlippedView` (defined in TiledScrollView.swift) is used as the document view in NSScrollView on macOS to ensure the coordinate system matches iOS (top-left origin). STUTiledLayer's internal `isHostViewFlipped_` flag handles this.

4. **xcodeproj MCP**: Use `mcp__xcodeproj__add_target`, `mcp__xcodeproj__add_synchronized_folder`, `mcp__xcodeproj__add_dependency`, and `mcp__xcodeproj__set_build_setting` for Task 1. The synchronized folder feature (Xcode 16+) means you don't need to manually add each Swift file to the project — they're picked up automatically.

5. **Build order**: The Example target depends on the STUTiledLayer framework target. Xcode resolves this via the target dependency added in Task 1.

6. **macOS App Lifecycle**: The macOS AppDelegate creates the window programmatically (no xib). The `@main` attribute on AppDelegate serves as the entry point for both platforms.
