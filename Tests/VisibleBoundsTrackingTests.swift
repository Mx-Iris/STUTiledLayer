import AppKit
import STUTiledLayer
import Testing

/// Covers how a tiled layer finds its visible region inside AppKit view and layer hierarchies.
///
/// Every test layer draws horizontal bands whose red channel encodes the content row, so a tile's
/// cached image reveals which content rows it holds and whether it sits at the matching place on
/// screen.
@Suite(.serialized)
@MainActor
struct VisibleBoundsTrackingTests {
    @Test("An unflipped document view shows its top content at the top of the clip view")
    func unflippedDocumentViewInScrollView() throws {
        let documentSize = CGSize(width: 256, height: 1024)
        let window = makeLayerBackedWindow(contentSize: CGSize(width: 256, height: 256))
        let contentView = try #require(window.contentView)
        let scrollView = NSScrollView(frame: contentView.bounds)
        contentView.addSubview(scrollView)
        let documentView = NSView(frame: CGRect(origin: .zero, size: documentSize))
        documentView.wantsLayer = true
        scrollView.documentView = documentView
        let tiledLayer = makeBandedLayer(size: documentSize)
        try #require(documentView.layer).addSublayer(tiledLayer)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: documentSize.height - scrollView.contentView.bounds.height))
        window.displayIfNeeded()

        tiledLayer.layoutIfNeeded()
        tiledLayer.display()

        try expectTilesShowContent(of: tiledLayer, in: documentView, covering: scrollView.documentVisibleRect)
    }

    @Test("The flip state comes from the view that hosts the tiled layer", arguments: [false, true])
    func hostViewFlipStateComesFromNearestView(hostViewIsFlipped: Bool) throws {
        let window = makeLayerBackedWindow(contentSize: CGSize(width: 256, height: 256))
        let contentView = try #require(window.contentView)
        let containerView = FlipConfigurableView(frame: contentView.bounds, isFlipped: !hostViewIsFlipped)
        contentView.addSubview(containerView)
        let hostView = FlipConfigurableView(frame: containerView.bounds, isFlipped: hostViewIsFlipped)
        hostView.wantsLayer = true
        containerView.addSubview(hostView)
        let tiledLayer = makeBandedLayer(size: hostView.bounds.size)
        try #require(hostView.layer).addSublayer(tiledLayer)
        window.displayIfNeeded()

        tiledLayer.layoutIfNeeded()
        tiledLayer.display()

        try expectTilesShowContent(of: tiledLayer, in: hostView, covering: hostView.bounds)
    }

    @Test("A clipping container inside a scrolled root still shows all of its tiles")
    func clippingContainerInsideScrolledRoot() throws {
        let rootLayer = CALayer()
        rootLayer.bounds = CGRect(x: 0, y: 100, width: 256, height: 256)
        let containerLayer = CALayer()
        containerLayer.masksToBounds = true
        containerLayer.frame = CGRect(x: 0, y: 100, width: 256, height: 128)
        rootLayer.addSublayer(containerLayer)
        let tiledLayer = makeBandedLayer(size: containerLayer.bounds.size)
        containerLayer.addSublayer(tiledLayer)

        tiledLayer.layoutIfNeeded()
        tiledLayer.display()

        let coveredRectangle = tileLayersWithContents(of: tiledLayer)
            .reduce(CGRect.null) { union, tileLayer in union.union(tileLayer.frame) }
        #expect(coveredRectangle.contains(tiledLayer.bounds),
                "The whole container is visible, so every tile must be displayed.")
    }

    @Test("Changing the geometry of an ancestor requests a new layout", arguments: AncestorGeometryChange.allCases)
    func ancestorGeometryChangeRequestsLayout(change: AncestorGeometryChange) throws {
        let rootLayer = CALayer()
        rootLayer.bounds = CGRect(x: 0, y: 0, width: 256, height: 256)
        let containerLayer = CALayer()
        containerLayer.frame = CGRect(x: 0, y: 0, width: 256, height: 1024)
        rootLayer.addSublayer(containerLayer)
        let tiledLayer = makeBandedLayer(size: containerLayer.bounds.size)
        containerLayer.addSublayer(tiledLayer)
        tiledLayer.layoutIfNeeded()
        tiledLayer.display()
        // Inserting the first tile layers marks the layer for layout once more; settle that first.
        tiledLayer.layoutIfNeeded()
        try #require(!tiledLayer.needsLayout())

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change.apply(to: containerLayer)
        CATransaction.commit()

        #expect(tiledLayer.needsLayout(), "Changing \(change) moves the visible region of the tiled layer.")
    }
}

enum AncestorGeometryChange: CaseIterable, Sendable, CustomStringConvertible {
    case position
    case sublayerTransform
    case geometryFlipped

    var description: String {
        switch self {
        case .position: "position"
        case .sublayerTransform: "sublayerTransform"
        case .geometryFlipped: "geometryFlipped"
        }
    }

    @MainActor
    func apply(to layer: CALayer) {
        switch self {
        case .position:
            layer.position.y -= 300
        case .sublayerTransform:
            layer.sublayerTransform = CATransform3DMakeTranslation(0, -300, 0)
        case .geometryFlipped:
            layer.isGeometryFlipped.toggle()
        }
    }
}

private final class FlipConfigurableView: NSView {
    private let configuredIsFlipped: Bool

    init(frame: CGRect, isFlipped: Bool) {
        configuredIsFlipped = isFlipped
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        configuredIsFlipped = false
        super.init(coder: coder)
    }

    override var isFlipped: Bool { configuredIsFlipped }
}

private let bandHeight: CGFloat = 16
private let redStepPerBand = 4

private func bandIndex(atContentRow contentRow: CGFloat) -> Int {
    Int(contentRow / bandHeight)
}

@MainActor
private func makeLayerBackedWindow(contentSize: CGSize) -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: contentSize),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView?.wantsLayer = true
    return window
}

/// A tiled layer whose content consists of 16-point bands, each filled with a red value that
/// encodes the band index in content coordinates (upper-left origin).
@MainActor
private func makeBandedLayer(size: CGSize) -> STUTiledLayer {
    let layer = STUTiledLayer()
    layer.contentsScale = 1
    layer.tileSizeMode = .custom
    layer.customTileSize = CGSize(width: 64, height: 64)
    layer.frame = CGRect(origin: .zero, size: size)
    layer.drawingBlock = { context, rectangle, _ in
        let firstBandIndex = bandIndex(atContentRow: rectangle.minY)
        let lastBandIndex = bandIndex(atContentRow: rectangle.maxY - 1)
        for currentBandIndex in firstBandIndex ... lastBandIndex {
            let red = CGFloat(currentBandIndex * redStepPerBand) / 255
            context.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: rectangle.minX, y: CGFloat(currentBandIndex) * bandHeight,
                                width: rectangle.width, height: bandHeight))
        }
    }
    return layer
}

@MainActor
private func tileLayersWithContents(of tiledLayer: STUTiledLayer) -> [CALayer] {
    (tiledLayer.sublayers ?? []).filter { $0.contents != nil }
}

/// Checks that the displayed tiles cover `visibleRectangle` (in host view coordinates) and that
/// every tile shows the content rows that belong at its on-screen position.
@MainActor
private func expectTilesShowContent(of tiledLayer: STUTiledLayer, in hostView: NSView,
                                    covering visibleRectangle: CGRect,
                                    sourceLocation: SourceLocation = #_sourceLocation) throws {
    let hostLayer = try #require(hostView.layer, sourceLocation: sourceLocation)
    var coveredRectangle = CGRect.null
    for tileLayer in tileLayersWithContents(of: tiledLayer) {
        let frameInHostView = tileLayer.convert(tileLayer.bounds, to: hostLayer)
        coveredRectangle = coveredRectangle.union(frameInHostView)
        // Layer contents are always displayed upright, so the first image row is the visual top.
        let topContentRow = hostView.isFlipped
            ? frameInHostView.minY
            : hostView.bounds.height - frameInHostView.maxY
        let bottomContentRow = topContentRow + frameInHostView.height - 1
        let image = try #require(tileLayer.contents.map { $0 as! CGImage }, sourceLocation: sourceLocation)
        let decodedBandIndices = try decodedBandIndices(of: image, sourceLocation: sourceLocation)
        #expect(decodedBandIndices.top == bandIndex(atContentRow: topContentRow),
                "Tile at \(frameInHostView) shows the wrong content at its top edge.",
                sourceLocation: sourceLocation)
        #expect(decodedBandIndices.bottom == bandIndex(atContentRow: bottomContentRow),
                "Tile at \(frameInHostView) shows the wrong content at its bottom edge.",
                sourceLocation: sourceLocation)
    }
    #expect(coveredRectangle.contains(visibleRectangle),
            "Displayed tiles cover \(coveredRectangle), but \(visibleRectangle) is visible.",
            sourceLocation: sourceLocation)
}

private func decodedBandIndices(of image: CGImage,
                                sourceLocation: SourceLocation) throws -> (top: Int, bottom: Int) {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB), sourceLocation: sourceLocation)
    let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                                         bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                         space: colorSpace,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                               sourceLocation: sourceLocation)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let bytes = try #require(context.data, sourceLocation: sourceLocation)
        .assumingMemoryBound(to: UInt8.self)
    // Bitmap memory starts with the top row of the image.
    func bandIndex(ofRow row: Int) -> Int {
        let red = Int(bytes[row * context.bytesPerRow])
        return Int((Double(red) / Double(redStepPerBand)).rounded())
    }
    return (bandIndex(ofRow: 0), bandIndex(ofRow: image.height - 1))
}
