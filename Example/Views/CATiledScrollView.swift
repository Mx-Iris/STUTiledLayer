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

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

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
        #if os(iOS)
        contentView.setNeedsDisplay()
        #elseif os(macOS)
        contentView.layer?.setNeedsDisplay()
        #endif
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
        let clipRect = context.boundingBoxOfClipPath
        drawingBlock?(context, clipRect)
    }
}
#endif
