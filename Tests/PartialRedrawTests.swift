import AppKit
import STUTiledLayer
import Testing

/// Covers redrawing part of a tile: on-screen tiles keep their cached pixels outside the
/// invalidated rectangle and only that rectangle is drawn again.
@Suite(.serialized)
@MainActor
struct PartialRedrawTests {
    private static let layerSize = CGSize(width: 512, height: 256)
    private static let tileSize = CGSize(width: 256, height: 256)

    @Test("Redrawing one cell draws only that cell")
    func redrawingOneCellDrawsOnlyThatCell() throws {
        let changedRectangle = CGRect(x: 96, y: 48, width: 24, height: 16)
        let originalImage = try patternedImage(size: Self.layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(originalImage, size: Self.layerSize, filling: changedRectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(changedRectangle)
        let pixels = try renderedPixels(of: layer)

        #expect(recorder.drawnArea == changedRectangle.width * changedRectangle.height)
        let referenceLayer = makeLayer(size: Self.layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: Self.tileSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("Redrawing two cells before the next display draws only those cells")
    func redrawingTwoCellsBeforeDisplayDrawsOnlyThoseCells() throws {
        let firstRectangle = CGRect(x: 96, y: 48, width: 24, height: 16)
        let secondRectangle = CGRect(x: 300, y: 120, width: 24, height: 16)
        let originalImage = try patternedImage(size: Self.layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(filledImage(originalImage, size: Self.layerSize, filling: firstRectangle),
                                     size: Self.layerSize, filling: secondRectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(firstRectangle)
        layer.setNeedsRedrawIn(secondRectangle)
        let pixels = try renderedPixels(of: layer)

        #expect(recorder.drawnArea == 2 * firstRectangle.width * firstRectangle.height)
        let referenceLayer = makeLayer(size: Self.layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: Self.tileSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("Invalidating distant cells of one tile draws only those cells")
    func distantRectanglesInOneTileAreDrawnSeparately() throws {
        // Like the clock cells of the Redraw demo on an iPad, where one wide tile holds parts of
        // two distant cells: the rectangle containing both covers more than half of the tile.
        let layerSize = CGSize(width: 1024, height: 512)
        let firstRectangle = CGRect(x: 96, y: 48, width: 24, height: 16)
        let secondRectangle = CGRect(x: 800, y: 400, width: 24, height: 16)
        let originalImage = try patternedImage(size: layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: layerSize, recorder: recorder, tileSize: layerSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(filledImage(originalImage, size: layerSize, filling: firstRectangle),
                                     size: layerSize, filling: secondRectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(firstRectangle)
        layer.setNeedsRedrawIn(secondRectangle)
        let pixels = try renderedPixels(of: layer)

        #expect(Set(recorder.drawnRectangles.map(RectangleKey.init))
                == [RectangleKey(firstRectangle), RectangleKey(secondRectangle)])
        let referenceLayer = makeLayer(size: layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: layerSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("Many scattered invalidations of one tile still match a complete redraw")
    func manyScatteredRectanglesMatchFullRedraw() throws {
        let layerSize = CGSize(width: 1024, height: 512)
        let rectangles = (0 ..< 6).map { index in
            CGRect(x: 40 + CGFloat(index) * 150, y: 30 + CGFloat(index % 3) * 150, width: 24, height: 16)
        }
        let originalImage = try patternedImage(size: layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: layerSize, recorder: recorder, tileSize: layerSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try rectangles.reduce(originalImage) { image, rectangle in
            try filledImage(image, size: layerSize, filling: rectangle)
        }
        recorder.replaceImage(updatedImage)
        for rectangle in rectangles {
            layer.setNeedsRedrawIn(rectangle)
        }
        let pixels = try renderedPixels(of: layer)

        // More separate parts than a tile tracks are drawn as the rectangle containing them.
        let containingRectangle = rectangles.dropFirst().reduce(rectangles[0]) { $0.union($1) }
        #expect(recorder.drawnArea <= containingRectangle.width * containingRectangle.height)
        let referenceLayer = makeLayer(size: layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: layerSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("A partial redraw matches a complete redraw", arguments: [
        PartialRedrawScenario(name: "whole pixels inside one tile", rectangle: CGRect(x: 96, y: 48, width: 24, height: 16)),
        PartialRedrawScenario(name: "fractional edges", rectangle: CGRect(x: 10.5, y: 20.25, width: 30.3, height: 7.7)),
        PartialRedrawScenario(name: "across two tiles", rectangle: CGRect(x: 240, y: 100, width: 32, height: 16)),
        PartialRedrawScenario(name: "fractional edges at twice the scale",
                              rectangle: CGRect(x: 33.25, y: 70.5, width: 20, height: 9.75), scale: 2),
        PartialRedrawScenario(name: "transparent content", rectangle: CGRect(x: 96, y: 48, width: 24, height: 16),
                              alpha: 0.5),
    ])
    func partialRedrawMatchesFullRedraw(_ scenario: PartialRedrawScenario) throws {
        let originalImage = try patternedImage(size: Self.layerSize, scale: scenario.scale, alpha: scenario.alpha)
        let recorder = DrawingRecorder(image: originalImage, imageScale: scenario.scale)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, scale: scenario.scale, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(originalImage, size: Self.layerSize, scale: scenario.scale,
                                     filling: scenario.rectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(scenario.rectangle)
        let pixels = try renderedPixels(of: layer)

        // Only the rectangle, rounded out to whole pixels, may be drawn again.
        let pixelRectangle = CGRect(x: floor(scenario.rectangle.minX * scenario.scale),
                                    y: floor(scenario.rectangle.minY * scenario.scale),
                                    width: 0, height: 0)
        let pixelWidth = ceil(scenario.rectangle.maxX * scenario.scale) - pixelRectangle.minX
        let pixelHeight = ceil(scenario.rectangle.maxY * scenario.scale) - pixelRectangle.minY
        let roundedOutArea = pixelWidth * pixelHeight / (scenario.scale * scenario.scale)
        #expect(recorder.drawnArea <= roundedOutArea + 0.001)
        let referenceLayer = makeLayer(size: Self.layerSize,
                                       recorder: DrawingRecorder(image: updatedImage, imageScale: scenario.scale),
                                       scale: scenario.scale, tileSize: Self.tileSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("Invalidating most of a tile redraws the whole tile")
    func invalidatingMostOfATileRedrawsTheWholeTile() throws {
        let changedRectangle = CGRect(x: 0, y: 0, width: 200, height: 200)
        let originalImage = try patternedImage(size: Self.layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(originalImage, size: Self.layerSize, filling: changedRectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(changedRectangle)
        let pixels = try renderedPixels(of: layer)

        #expect(recorder.drawnArea == Self.tileSize.width * Self.tileSize.height)
        let referenceLayer = makeLayer(size: Self.layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: Self.tileSize)
        #expect(try pixels == renderedPixels(of: referenceLayer))
    }

    @Test("Moving content after an invalidation does not reuse the stale pixels")
    func invalidatingBeforeMovingDoesNotReuseStalePixels() throws {
        let changedRectangle = CGRect(x: 96, y: 48, width: 24, height: 16)
        let originalImage = try patternedImage(size: Self.layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let editedImage = try filledImage(originalImage, size: Self.layerSize, filling: changedRectangle)
        recorder.replaceImage(editedImage)
        layer.setNeedsRedrawIn(changedRectangle)
        let sourceRectangle = CGRect(origin: .zero, size: Self.layerSize)
        let offset = CGSize(width: 0, height: 20)
        let movedEditedImage = try movedImage(editedImage, sourceRectangle: sourceRectangle, offset: offset,
                                              size: Self.layerSize)
        recorder.replaceImage(movedEditedImage)
        layer.moveContents(in: sourceRectangle, by: offset)

        let referenceLayer = makeLayer(size: Self.layerSize, recorder: DrawingRecorder(image: movedEditedImage),
                                       tileSize: Self.tileSize)
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("A tile scrolled away before its partial redraw is drawn again completely")
    func tileLosingItsLayerDiscardsPendingRedraw() throws {
        let changedRectangle = CGRect(x: 16, y: 10, width: 24, height: 16)
        let scroller = try ScrolledTiledLayer()
        _ = try scroller.renderedPixels(atOffset: 0)

        let updatedImage = try filledImage(scroller.image, size: ScrolledTiledLayer.layerSize, filling: changedRectangle)
        scroller.recorder.replaceImage(updatedImage)
        scroller.tiledLayer.setNeedsRedrawIn(changedRectangle)
        _ = try scroller.renderedPixels(atOffset: 2048)

        let reference = try ScrolledTiledLayer(image: updatedImage)
        #expect(try scroller.renderedPixels(atOffset: 0) == reference.renderedPixels(atOffset: 0))
    }

    @Test("Changing the tile size after an invalidation does not reuse the stale pixels")
    func resizingTilesAfterAnInvalidationDoesNotReuseStalePixels() throws {
        let changedRectangle = CGRect(x: 96, y: 48, width: 24, height: 16)
        let originalImage = try patternedImage(size: Self.layerSize)
        let recorder = DrawingRecorder(image: originalImage)
        let layer = makeLayer(size: Self.layerSize, recorder: recorder, tileSize: Self.tileSize)
        _ = try renderedPixels(of: layer)

        let updatedImage = try filledImage(originalImage, size: Self.layerSize, filling: changedRectangle)
        recorder.replaceImage(updatedImage)
        layer.setNeedsRedrawIn(changedRectangle)
        let resizedTileSize = CGSize(width: 128, height: 128)
        layer.customTileSize = resizedTileSize

        let referenceLayer = makeLayer(size: Self.layerSize, recorder: DrawingRecorder(image: updatedImage),
                                       tileSize: resizedTileSize)
        #expect(try renderedPixels(of: layer) == renderedPixels(of: referenceLayer))
    }

    @Test("A partly stale tile that loses its layer under memory pressure is drawn again completely")
    func memoryPressureDiscardsPendingRedrawOfHiddenTiles() throws {
        let changedRectangle = CGRect(x: 16, y: 10, width: 24, height: 16)
        let scroller = try ScrolledTiledLayer()
        _ = try scroller.renderedPixels(atOffset: 0)
        // The first tiles are no longer visible but keep their layers.
        _ = try scroller.renderedPixels(atOffset: 128)

        let updatedImage = try filledImage(scroller.image, size: ScrolledTiledLayer.layerSize, filling: changedRectangle)
        scroller.recorder.replaceImage(updatedImage)
        scroller.tiledLayer.setNeedsRedrawIn(changedRectangle)
        NotificationCenter.default.post(name: Notification.Name("STUDidReceiveMemoryPressureNotification"),
                                        object: nil)

        let reference = try ScrolledTiledLayer(image: updatedImage)
        #expect(try scroller.renderedPixels(atOffset: 0) == reference.renderedPixels(atOffset: 0))
    }

    @Test("An invalidated tile outside the visible area does not keep showing stale pixels")
    func invalidatedTileOutsideTheVisibleAreaIsCleared() throws {
        let changedRectangle = CGRect(x: 16, y: 10, width: 24, height: 16)
        let scroller = try ScrolledTiledLayer()
        _ = try scroller.renderedPixels(atOffset: 0)
        // The first tiles are no longer visible but keep their layers and images.
        _ = try scroller.renderedPixels(atOffset: 128)

        scroller.recorder.replaceImage(try filledImage(scroller.image, size: ScrolledTiledLayer.layerSize,
                                                 filling: changedRectangle))
        scroller.tiledLayer.setNeedsRedrawIn(changedRectangle)

        // Snapshots and animated scrolling can show layers outside the visible area.
        let changedPoint = CGPoint(x: changedRectangle.midX, y: changedRectangle.midY)
        let tileLayers = (scroller.tiledLayer.sublayers ?? []).filter { $0.frame.contains(changedPoint) }
        #expect(tileLayers.allSatisfy { $0.contents == nil })
    }

    @Test("A tile scrolled out of view before the next layout does not keep its stale pixels")
    func invalidatingBeforeTheLayoutOfAScrollClearsTilesThatLeftTheView() throws {
        let changedRectangle = CGRect(x: 16, y: 10, width: 24, height: 16)
        let scroller = try ScrolledTiledLayer()
        _ = try scroller.renderedPixels(atOffset: 0)

        // The host has scrolled, but the tiled layer has not been laid out since.
        scroller.moveHost(toOffset: 128)
        scroller.recorder.replaceImage(try filledImage(scroller.image, size: ScrolledTiledLayer.layerSize,
                                                 filling: changedRectangle))
        scroller.tiledLayer.setNeedsRedrawIn(changedRectangle)
        _ = try scroller.renderedPixels(atOffset: 128)

        let changedPoint = CGPoint(x: changedRectangle.midX, y: changedRectangle.midY)
        let tileLayers = (scroller.tiledLayer.sublayers ?? []).filter { $0.frame.contains(changedPoint) }
        #expect(tileLayers.allSatisfy { $0.contents == nil })
    }

    @Test("A cached tile without a layer is drawn again completely after an invalidation")
    func offscreenCachedTileIsDiscarded() throws {
        let changedRectangle = CGRect(x: 16, y: 10, width: 24, height: 16)
        let scroller = try ScrolledTiledLayer()
        _ = try scroller.renderedPixels(atOffset: 0)
        _ = try scroller.renderedPixels(atOffset: 2048)

        let updatedImage = try filledImage(scroller.image, size: ScrolledTiledLayer.layerSize, filling: changedRectangle)
        scroller.recorder.replaceImage(updatedImage)
        scroller.tiledLayer.setNeedsRedrawIn(changedRectangle)

        let reference = try ScrolledTiledLayer(image: updatedImage)
        #expect(try scroller.renderedPixels(atOffset: 0) == reference.renderedPixels(atOffset: 0))
    }
}

struct PartialRedrawScenario: Sendable, CustomTestStringConvertible {
    let name: String
    let rectangle: CGRect
    var scale: CGFloat = 1
    var alpha: CGFloat = 1

    var testDescription: String { name }
}

/// A tall tiled layer inside a 128-point clipping host, scrolled by moving the host's bounds.
@MainActor
private final class ScrolledTiledLayer {
    static let layerSize = CGSize(width: 128, height: 4096)

    let image: CGImage
    let recorder: DrawingRecorder
    let tiledLayer: STUTiledLayer
    private let hostLayer = CALayer()

    init(image: CGImage? = nil) throws {
        self.image = try image ?? patternedImage(size: Self.layerSize)
        recorder = DrawingRecorder(image: self.image)
        tiledLayer = makeLayer(size: Self.layerSize, recorder: recorder)
        tiledLayer.frame = CGRect(origin: .zero, size: Self.layerSize)
        hostLayer.masksToBounds = true
        hostLayer.bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
        hostLayer.addSublayer(tiledLayer)
    }

    /// Scrolls the host without laying out the tiled layer.
    func moveHost(toOffset offset: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostLayer.bounds.origin.y = offset
        CATransaction.commit()
    }

    func renderedPixels(atOffset offset: CGFloat) throws -> Data {
        moveHost(toOffset: offset)
        tiledLayer.layoutIfNeeded()
        tiledLayer.display()
        let context = try bitmapContext(size: hostLayer.bounds.size)
        context.translateBy(x: 0, y: -offset)
        hostLayer.render(in: context)
        let bytes = try #require(context.data)
        let pixels = Data(bytes: bytes, count: context.bytesPerRow * context.height)
        // Guards against comparing two blank renderings, which would pass for the wrong reason.
        try #require(pixels.contains { $0 != 0 }, "The host must show tiled content at offset \(offset).")
        return pixels
    }
}

/// Returns `image` with `rectangle` (in points, upper-left origin) filled with an opaque color.
private func filledImage(_ image: CGImage, size: CGSize, scale: CGFloat = 1, filling rectangle: CGRect) throws -> CGImage {
    let context = try bitmapContext(size: CGSize(width: size.width * scale, height: size.height * scale))
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.setBlendMode(.copy)
    drawUprightImage(image, in: context, scale: scale)
    context.setBlendMode(.normal)
    context.setFillColor(red: 0, green: 0.8, blue: 0.9, alpha: 1)
    context.fill(rectangle)
    return try #require(context.makeImage())
}
