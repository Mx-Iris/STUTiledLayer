import AppKit
import STUTiledLayer
import Testing

/// Covers how prerender tasks are scheduled ahead of the scroll direction.
@Suite(.serialized)
@MainActor
struct PrerenderSchedulingTests {
    @Test("Several prerender tasks run at the same time while scrolling vertically")
    func severalPrerenderTasksRunConcurrentlyWhileScrollingVertically() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0.03)
        // The first layout moves the visible center away from the origin, which counts as
        // scrolling down.
        stage.scroll(to: 0)
        try await stage.waitUntil(timeout: 2) { stage.probe.prerenderedRectangles.count >= 2 }

        #expect(stage.probe.maximumConcurrentPrerenders >= 2)
    }

    @Test("Prerendering continues after scrolling stops and ends with the sector")
    func prerenderingContinuesAfterScrollingStopsUntilTheSectorIsComplete() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0)
        stage.scroll(to: 0)
        let expectedRectangles = stage.sectorBelowVisibleArea()
        try await stage.waitUntil(timeout: 3) {
            stage.probe.prerenderedRectangles.count >= expectedRectangles.count
        }
        try await Task.sleep(for: .milliseconds(200))
        stage.driveLayout()

        let prerendered = Set(stage.probe.prerenderedRectangles.map(RectangleKey.init))
        #expect(prerendered == Set(expectedRectangles.map(RectangleKey.init)),
                "Exactly the tiles of the sector ahead of the scroll direction are prerendered.")
        #expect(!stage.tiledLayer.needsLayout(), "No further layout is requested once the sector is complete.")
    }

    @Test("Invalidating the content does not start prerendering until the next scroll")
    func invalidationDoesNotRestartPrerendering() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0)
        stage.scroll(to: 0)
        let sectorTileCount = stage.sectorBelowVisibleArea().count
        try await stage.waitUntil(timeout: 3) { stage.probe.prerenderedRectangles.count >= sectorTileCount }
        try await Task.sleep(for: .milliseconds(100))
        stage.driveLayout()
        let startedBeforeInvalidation = stage.probe.startedPrerenderCount

        stage.tiledLayer.setNeedsRedraw()
        stage.driveLayout()
        try await Task.sleep(for: .milliseconds(200))
        stage.driveLayout()

        #expect(stage.probe.startedPrerenderCount == startedBeforeInvalidation,
                "Repeated invalidations must not make the main thread wait for discarded prerendering.")
    }

    @Test("Changing the tile size does not start prerendering until the next scroll")
    func resizingTilesDoesNotRestartPrerendering() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0.02)
        stage.scroll(to: 0)
        try await stage.waitUntil(timeout: 2) { stage.probe.startedPrerenderCount >= 1 }

        // Live window resizing changes automatic tile sizes in every frame; each resize waits for
        // the prerender tasks whose tiles it reuses, so it must not start new ones.
        // 33-point tiles straddle the cached 32-point ones, so the sector cannot be patched from them.
        stage.tiledLayer.customTileSize = CGSize(width: 33, height: 33)
        stage.driveLayout()
        let startedAfterResize = stage.probe.startedPrerenderCount
        for _ in 0 ..< 30 {
            try await Task.sleep(for: .milliseconds(10))
            stage.driveLayout()
        }

        #expect(stage.probe.startedPrerenderCount - startedAfterResize <= 4)
    }

    @Test("Memory pressure stops prerendering until the next scroll")
    func memoryPressureStopsPrerendering() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0.02)
        stage.scroll(to: 0)
        try await stage.waitUntil(timeout: 2) { stage.probe.startedPrerenderCount >= 1 }

        NotificationCenter.default.post(name: Notification.Name("STUDidReceiveMemoryPressureNotification"),
                                        object: nil)
        let startedAtRelease = stage.probe.startedPrerenderCount
        for _ in 0 ..< 30 {
            try await Task.sleep(for: .milliseconds(10))
            stage.driveLayout()
        }

        // Tasks that were already past their cancellation check may still draw; nothing new may start.
        #expect(stage.probe.startedPrerenderCount - startedAtRelease <= 4)
        #expect(stage.probe.startedPrerenderCount < stage.sectorBelowVisibleArea().count)
    }

    @Test("Display waits for every visible prerender task")
    func displayAwaitsEveryVisiblePrerenderTask() async throws {
        let stage = try PrerenderStage(prerenderDrawingDuration: 0.05)
        stage.scroll(to: 0)
        try await stage.waitUntil(timeout: 2) { stage.probe.startedPrerenderCount >= 1 }
        // Bring the tiles that are being prerendered into view before their tasks finish.
        stage.scroll(to: 4 * PrerenderStage.tileSide)

        #expect(stage.visibleAreaIsCompletelyDisplayed())
        let reference = try PrerenderStage(prerenderDrawingDuration: 0)
        reference.scroll(to: 4 * PrerenderStage.tileSide)
        #expect(try stage.renderedPixels() == reference.renderedPixels())
    }
}

/// Records prerender drawing calls, which run on the prerender queue, and optionally makes them
/// take a while so that overlapping tasks become observable.
final class PrerenderProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let prerenderDrawingDuration: TimeInterval
    private var runningPrerenders = 0
    private var maximumRunning = 0
    private var started = 0
    private var rectangles: [CGRect] = []

    init(prerenderDrawingDuration: TimeInterval) {
        self.prerenderDrawingDuration = prerenderDrawingDuration
    }

    var maximumConcurrentPrerenders: Int { lock.withLock { maximumRunning } }
    var startedPrerenderCount: Int { lock.withLock { started } }
    var prerenderedRectangles: [CGRect] { lock.withLock { rectangles } }

    func draw(in rectangle: CGRect, context: CGContext, recorder: DrawingRecorder) {
        let isPrerender = qos_class_self() == QOS_CLASS_USER_INITIATED
        if isPrerender {
            lock.withLock {
                started += 1
                runningPrerenders += 1
                maximumRunning = max(maximumRunning, runningPrerenders)
            }
            if prerenderDrawingDuration > 0 { Thread.sleep(forTimeInterval: prerenderDrawingDuration) }
        }
        recorder.draw(in: rectangle, context: context)
        if isPrerender {
            lock.withLock {
                runningPrerenders -= 1
                rectangles.append(rectangle)
            }
        }
    }
}

/// A tall tiled layer with 32-point tiles inside a 128×256-point clipping host that scrolls
/// vertically by moving the host's bounds.
@MainActor
final class PrerenderStage {
    static let tileSide: CGFloat = 32
    static let visibleSize = CGSize(width: 128, height: 256)
    static let layerSize = CGSize(width: 128, height: 8192)

    let probe: PrerenderProbe
    let tiledLayer: STUTiledLayer
    private let hostLayer = CALayer()

    init(prerenderDrawingDuration: TimeInterval) throws {
        let recorder = DrawingRecorder(image: try patternedImage(size: Self.layerSize))
        let probe = PrerenderProbe(prerenderDrawingDuration: prerenderDrawingDuration)
        self.probe = probe
        tiledLayer = makeLayer(size: Self.layerSize, recorder: recorder,
                               tileSize: CGSize(width: Self.tileSide, height: Self.tileSide))
        tiledLayer.drawingBlock = { context, rectangle, _ in
            probe.draw(in: rectangle, context: context, recorder: recorder)
        }
        tiledLayer.frame = CGRect(origin: .zero, size: Self.layerSize)
        hostLayer.masksToBounds = true
        hostLayer.bounds = CGRect(origin: .zero, size: Self.visibleSize)
        hostLayer.addSublayer(tiledLayer)
    }

    var visibleRectangle: CGRect { hostLayer.bounds }

    func scroll(to offset: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostLayer.bounds.origin.y = offset
        CATransaction.commit()
        driveLayout()
    }

    /// Does what Core Animation does at the end of a frame for a layer in a window.
    func driveLayout() {
        tiledLayer.layoutIfNeeded()
        if tiledLayer.needsDisplay() { tiledLayer.display() }
        CATransaction.flush()
    }

    /// Runs the main queue, laying out whenever the layer asks for it, until `condition` holds.
    func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            try #require(Date() < deadline, "Timed out waiting for prerendering.")
            try await Task.sleep(for: .milliseconds(10))
            driveLayout()
        }
    }

    /// The tiles between the bottom of the visible area and the end of the prerender area, which
    /// extends twice the visible height around the visible center (clamped to the layer).
    func sectorBelowVisibleArea() -> [CGRect] {
        let visible = visibleRectangle
        let prerenderHeight = 2 * visible.height
        let prerenderStart = max(0, min(visible.midY - prerenderHeight / 2, Self.layerSize.height - prerenderHeight))
        let prerenderEnd = min(prerenderStart + prerenderHeight, Self.layerSize.height)
        var rectangles: [CGRect] = []
        var y = (visible.maxY / Self.tileSide).rounded(.up) * Self.tileSide
        while y < prerenderEnd {
            var x: CGFloat = 0
            while x < Self.layerSize.width {
                rectangles.append(CGRect(x: x, y: y, width: Self.tileSide, height: Self.tileSide))
                x += Self.tileSide
            }
            y += Self.tileSide
        }
        return rectangles
    }

    func visibleAreaIsCompletelyDisplayed() -> Bool {
        let displayedFrames = (tiledLayer.sublayers ?? []).filter { $0.contents != nil }.map(\.frame)
        let visible = visibleRectangle
        var y = visible.minY + Self.tileSide / 2
        while y < visible.maxY {
            var x = visible.minX + Self.tileSide / 2
            while x < visible.maxX {
                let point = CGPoint(x: x, y: y)
                if !displayedFrames.contains(where: { $0.contains(point) }) { return false }
                x += Self.tileSide
            }
            y += Self.tileSide
        }
        return true
    }

    func renderedPixels() throws -> Data {
        let context = try bitmapContext(size: Self.visibleSize)
        context.translateBy(x: 0, y: -hostLayer.bounds.minY)
        hostLayer.render(in: context)
        let bytes = try #require(context.data)
        let pixels = Data(bytes: bytes, count: context.bytesPerRow * context.height)
        try #require(pixels.contains { $0 != 0 }, "The host must show tiled content.")
        return pixels
    }
}

/// A hashable stand-in for CGRect, which is not Hashable.
struct RectangleKey: Hashable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    init(_ rectangle: CGRect) {
        x = rectangle.minX
        y = rectangle.minY
        width = rectangle.width
        height = rectangle.height
    }
}
