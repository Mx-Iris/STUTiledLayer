import AppKit
import STUTiledLayer
import Testing

@Suite(.serialized)
@MainActor
struct ContentTranslationTests {
    @Test("Inserting content at the top redraws only the boundary tiles")
    func insertingContentAtTopReusesCachedPixels() throws {
        let originalSize = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: originalSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: originalSize, recorder: recorder)
        _ = try renderedPixels(of: layer)

        let updatedSize = CGSize(width: 128, height: 276)
        let sourceRectangle = CGRect(origin: .zero, size: originalSize)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle,
                                         offset: offset, size: updatedSize)
        recorder.replaceImage(updatedImage)
        layer.bounds.size = updatedSize
        layer.moveContents(in: sourceRectangle, by: offset)

        let movedPixels = try renderedPixels(of: layer)
        let referenceLayer = makeLayer(size: updatedSize, recorder: DrawingRecorder(image: updatedImage))
        #expect(movedPixels == (try renderedPixels(of: referenceLayer)))
        #expect(recorder.drawnArea <= 128 * 64,
                "The inserted strip may redraw its tile row, but the remaining cached content must be reused.")
    }

    @Test("Moving a region matches a complete redraw", arguments: [
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 0, height: 64)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 20, height: 0)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: -20, height: 0)),
        TranslationScenario(source: CGRect(x: 0, y: 20, width: 192, height: 236), offset: CGSize(width: 0, height: -20), size: CGSize(width: 192, height: 236)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 20, height: 32)),
        TranslationScenario(source: CGRect(x: 64, y: 64, width: 128, height: 128), offset: CGSize(width: -64, height: 64)),
        TranslationScenario(source: CGRect(x: 7, y: 75, width: 125, height: 109), offset: CGSize(width: 37, height: -41)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 64, height: 64), offset: CGSize(width: 128, height: 192)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 0, height: 300), size: CGSize(width: 192, height: 556)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 0, height: 20.5)),
        TranslationScenario(source: CGRect(x: 0, y: 0, width: 192, height: 256), offset: CGSize(width: 0, height: 0.5), scale: 2),
    ])
    func translatedRegionMatchesFullRedraw(_ scenario: TranslationScenario) throws {
        let originalSize = CGSize(width: 192, height: 256)
        let originalImage = try patternedImage(size: originalSize, scale: scenario.scale)
        let recorder = DrawingRecorder(image: originalImage, imageScale: scenario.scale)
        let layer = makeLayer(size: originalSize, recorder: recorder, scale: scenario.scale)
        _ = try renderedPixels(of: layer)
        let updatedImage = try movedImage(originalImage, sourceRectangle: scenario.source,
                                         offset: scenario.offset, size: scenario.size, scale: scenario.scale)
        recorder.replaceImage(updatedImage)
        layer.bounds.size = scenario.size
        layer.moveContents(in: scenario.source, by: scenario.offset)
        let referenceLayer = makeLayer(size: scenario.size, recorder: DrawingRecorder(image: updatedImage, imageScale: scenario.scale),
                                       scale: scenario.scale)
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("Missing source pixels are redrawn instead of reused")
    func invalidatedSourceTilesAreNotReused() throws {
        let size = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        layer.setNeedsRedrawIn(CGRect(x: 0, y: 64, width: 64, height: 64))
        let sourceRectangle = CGRect(origin: .zero, size: size)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle, offset: offset, size: size)
        recorder.replaceImage(updatedImage)
        layer.moveContents(in: sourceRectangle, by: offset)
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
        #expect(recorder.drawnArea < size.width * size.height)
    }

    @Test("Consecutive moves before display preserve the latest content")
    func consecutiveMovesBeforeDisplay() throws {
        let size = CGSize(width: 128, height: 256)
        var image = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: image)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        let sourceRectangle = CGRect(origin: .zero, size: size)
        for offset in [CGSize(width: 0, height: 20), CGSize(width: 16, height: 0), CGSize(width: 0, height: -12)] {
            image = try movedImage(image, sourceRectangle: sourceRectangle, offset: offset, size: size)
            recorder.replaceImage(image)
            layer.moveContents(in: sourceRectangle, by: offset)
        }
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: image))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("A scale change redraws at the new resolution")
    func scaleChangeDoesNotReuseOldResolution() throws {
        let size = CGSize(width: 128, height: 256)
        let image = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: image)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        let sourceRectangle = CGRect(origin: .zero, size: size)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(image, sourceRectangle: sourceRectangle, offset: offset, size: size)
        recorder.replaceImage(updatedImage)
        layer.contentsScale = 2
        layer.moveContents(in: sourceRectangle, by: offset)
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage), scale: 2)
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("Zero displacement preserves every cached tile")
    func zeroDisplacementDoesNotRedraw() throws {
        let size = CGSize(width: 128, height: 256)
        let image = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: image)
        let layer = makeLayer(size: size, recorder: recorder)
        let originalPixels = try renderedPixels(of: layer)
        recorder.replaceImage(image)
        layer.moveContents(in: CGRect(origin: .zero, size: size), by: .zero)
        #expect(try renderedPixels(of: layer) == originalPixels)
        #expect(recorder.drawnArea == 0)
    }

    @Test("Moving before the first display draws the current data")
    func movementWithoutCachedTiles() throws {
        let originalSize = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: originalSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: originalSize, recorder: recorder)
        let updatedSize = CGSize(width: 128, height: 276)
        let sourceRectangle = CGRect(origin: .zero, size: originalSize)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle,
                                         offset: offset, size: updatedSize)
        recorder.replaceImage(updatedImage)
        layer.bounds.size = updatedSize
        layer.moveContents(in: sourceRectangle, by: offset)
        let referenceLayer = makeLayer(size: updatedSize, recorder: DrawingRecorder(image: updatedImage))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("Nonfinite movement conservatively redraws the current data")
    func nonfiniteMovementDoesNotRetainStalePixels() throws {
        let size = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        let sourceRectangle = CGRect(origin: .zero, size: size)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle,
                                         offset: CGSize(width: 0, height: 20), size: size)
        recorder.replaceImage(updatedImage)
        layer.moveContents(in: sourceRectangle, by: CGSize(width: 0, height: CGFloat.nan))
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("Transparent pixels survive cache composition")
    func transparentContentMatchesFullRedraw() throws {
        let size = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: size, alpha: 0.5)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        let sourceRectangle = CGRect(origin: .zero, size: size)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle, offset: offset, size: size)
        recorder.replaceImage(updatedImage)
        layer.moveContents(in: sourceRectangle, by: offset)
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
        #expect(recorder.drawnArea <= 128 * 64)
    }

    @Test("Additional edits can invalidate a region after moving cached content")
    func localInvalidationAfterMovement() throws {
        let size = CGSize(width: 128, height: 256)
        let originalImage = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: size, recorder: recorder)
        _ = try renderedPixels(of: layer)
        let sourceRectangle = CGRect(origin: .zero, size: size)
        let offset = CGSize(width: 0, height: 20)
        let translatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle, offset: offset, size: size)
        let changedRectangle = CGRect(x: 64, y: 192, width: 16, height: 16)
        let context = try bitmapContext(size: size)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        drawUprightImage(translatedImage, in: context)
        context.setFillColor(red: 0, green: 1, blue: 1, alpha: 1)
        context.fill(changedRectangle)
        let updatedImage = try #require(context.makeImage())
        recorder.replaceImage(updatedImage)
        layer.moveContents(in: sourceRectangle, by: offset)
        layer.setNeedsRedrawIn(changedRectangle)
        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage))
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
        #expect(recorder.drawnArea <= 128 * 64 + 64 * 64)
    }

    @Test("Moving content cancels an active pre-render before reusing images")
    func movingContentCancelsPendingPrerender() throws {
        let size = CGSize(width: 128, height: 512)
        let originalImage = try patternedImage(size: size)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: size, recorder: recorder)
        let hostLayer = CALayer()
        hostLayer.masksToBounds = true
        hostLayer.bounds = CGRect(x: 0, y: 128, width: 128, height: 128)
        layer.frame = CGRect(origin: .zero, size: size)
        hostLayer.addSublayer(layer)
        _ = try renderedPixels(of: layer)
        hostLayer.bounds.origin.y = 0
        _ = try renderedPixels(of: layer)

        let gate = PrerenderGate()
        // Assign once before warming the cache again: replacing the block invalidates its images.
        layer.drawingBlock = { context, rectangle, cancellationFlag in
            if rectangle.minY >= 256, gate.waitForCancellation(cancellationFlag) { return }
            recorder.draw(in: rectangle, context: context)
        }
        hostLayer.bounds.origin.y = 128
        _ = try renderedPixels(of: layer)
        hostLayer.bounds.origin.y = 0
        _ = try renderedPixels(of: layer)
        hostLayer.bounds.origin.y = 128
        layer.layoutIfNeeded()
        layer.display()
        let didStart = gate.started.wait(timeout: .now() + 5) == .success
        defer { gate.release.signal() }
        try #require(didStart, "The fixture must exercise an actual asynchronous pre-render.")

        let sourceRectangle = CGRect(origin: .zero, size: size)
        let offset = CGSize(width: 0, height: 20)
        let updatedImage = try movedImage(originalImage, sourceRectangle: sourceRectangle, offset: offset, size: size)
        recorder.replaceImage(updatedImage)
        layer.moveContents(in: sourceRectangle, by: offset)
        #expect(gate.cancelled.wait(timeout: .now() + 1) == .success)
        gate.release.signal()

        hostLayer.bounds.origin.y = 256
        layer.layoutIfNeeded()
        layer.display()
        let actualContext = try bitmapContext(size: hostLayer.bounds.size)
        hostLayer.render(in: actualContext)
        let actualBytes = try #require(actualContext.data)
        let actualPixels = Data(bytes: actualBytes, count: actualContext.bytesPerRow * actualContext.height)

        let referenceLayer = makeLayer(size: size, recorder: DrawingRecorder(image: updatedImage))
        let referenceHost = CALayer()
        referenceHost.masksToBounds = true
        referenceHost.bounds = hostLayer.bounds
        referenceLayer.frame = CGRect(origin: .zero, size: size)
        referenceHost.addSublayer(referenceLayer)
        referenceLayer.layoutIfNeeded()
        referenceLayer.display()
        let referenceContext = try bitmapContext(size: referenceHost.bounds.size)
        referenceHost.render(in: referenceContext)
        let referenceBytes = try #require(referenceContext.data)
        #expect(actualPixels == Data(bytes: referenceBytes, count: referenceContext.bytesPerRow * referenceContext.height))
    }
}

private final class PrerenderGate: @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let cancelled = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private let accessQueue = DispatchQueue(label: "STUTiledLayerTests.PrerenderGate")
    private var hasBlocked = false

    func waitForCancellation(_ cancellationFlag: UnsafePointer<STUCancellationFlag>) -> Bool {
        let shouldBlock = accessQueue.sync {
            if hasBlocked { return false }
            hasBlocked = true
            return true
        }
        guard shouldBlock else { return false }
        started.signal()
        let deadline = DispatchTime.now() + 5
        while DispatchTime.now() < deadline {
            if STUCancellationFlagGetValue(cancellationFlag) {
                cancelled.signal()
                return true
            }
            if release.wait(timeout: .now() + .milliseconds(1)) == .success { return false }
        }
        return false
    }
}

struct TranslationScenario: Sendable {
    let source: CGRect
    let offset: CGSize
    var size = CGSize(width: 192, height: 256)
    var scale: CGFloat = 1
}

private final class DrawingRecorder: @unchecked Sendable {
    private let accessQueue = DispatchQueue(label: "STUTiledLayerTests.DrawingRecorder", attributes: .concurrent)
    private var image: CGImage
    private var drawingRectangles: [CGRect] = []
    private let imageScale: CGFloat

    init(image: CGImage, imageScale: CGFloat = 1) {
        self.image = image
        self.imageScale = imageScale
    }

    var drawnArea: CGFloat {
        accessQueue.sync {
            drawingRectangles.reduce(0) { area, rectangle in area + rectangle.width * rectangle.height }
        }
    }

    func replaceImage(_ image: CGImage) {
        accessQueue.sync(flags: .barrier) {
            self.image = image
            drawingRectangles.removeAll()
        }
    }

    func draw(in rectangle: CGRect, context: CGContext) {
        let currentImage = accessQueue.sync(flags: .barrier) {
            drawingRectangles.append(rectangle)
            return image
        }
        drawUprightImage(currentImage, in: context, scale: imageScale)
    }
}

@MainActor
private func makeLayer(size: CGSize, recorder: DrawingRecorder, scale: CGFloat = 1) -> STUTiledLayer {
    let layer = STUTiledLayer()
    layer.contentsScale = scale
    layer.tileSizeMode = .custom
    layer.customTileSize = CGSize(width: 64, height: 64)
    layer.bounds = CGRect(origin: .zero, size: size)
    layer.drawingBlock = { context, rectangle, _ in
        recorder.draw(in: rectangle, context: context)
    }
    return layer
}

@MainActor
private func renderedPixels(of layer: STUTiledLayer) throws -> Data {
    layer.layoutIfNeeded()
    layer.display()
    let context = try bitmapContext(size: CGSize(width: layer.bounds.width * layer.contentsScale,
                                               height: layer.bounds.height * layer.contentsScale))
    context.scaleBy(x: layer.contentsScale, y: layer.contentsScale)
    layer.render(in: context)
    let bytes = try #require(context.data)
    return Data(bytes: bytes, count: context.bytesPerRow * context.height)
}

private func bitmapContext(size: CGSize) throws -> CGContext {
    try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                           bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4,
                           space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
}

private func patternedImage(size: CGSize, scale: CGFloat = 1, alpha: CGFloat = 1) throws -> CGImage {
    let context = try bitmapContext(size: CGSize(width: size.width * scale, height: size.height * scale))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    for rowIndex in 0 ..< Int(ceil(size.height / 8)) {
        for columnIndex in 0 ..< Int(ceil(size.width / 8)) {
            context.setFillColor(red: CGFloat((rowIndex * 17 + columnIndex * 13) % 255) / 255,
                                 green: CGFloat((rowIndex * 37 + columnIndex * 7) % 255) / 255,
                                 blue: CGFloat((rowIndex * 3 + columnIndex * 43) % 255) / 255,
                                 alpha: alpha)
            context.fill(CGRect(x: columnIndex * 8, y: rowIndex * 8, width: 8, height: 8))
        }
    }
    return try #require(context.makeImage())
}

private func movedImage(_ originalImage: CGImage, sourceRectangle: CGRect,
                        offset: CGSize, size: CGSize, scale: CGFloat = 1) throws -> CGImage {
    let context = try bitmapContext(size: CGSize(width: size.width * scale, height: size.height * scale))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.setBlendMode(.copy)
    context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(origin: .zero, size: size))
    drawUprightImage(originalImage, in: context, scale: scale)
    context.fill(sourceRectangle)
    context.clip(to: sourceRectangle.offsetBy(dx: offset.width, dy: offset.height))
    context.translateBy(x: offset.width, y: offset.height)
    drawUprightImage(originalImage, in: context, scale: scale)
    return try #require(context.makeImage())
}

private func drawUprightImage(_ image: CGImage, in context: CGContext, scale: CGFloat = 1) {
    context.saveGState()
    context.translateBy(x: 0, y: CGFloat(image.height) / scale)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    context.restoreGState()
}
