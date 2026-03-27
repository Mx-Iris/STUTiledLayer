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

    var tileSizeMode: STUTiledLayer.TileSizeMode {
        get { tiledLayer.tileSizeMode }
        set { tiledLayer.tileSizeMode = newValue }
    }

    var customTileSize: CGSize {
        get { tiledLayer.customTileSize }
        set { tiledLayer.customTileSize = newValue }
    }

    func redraw() {
        tiledLayer.setNeedsRedraw()
    }

    func redrawRect(_ rect: CGRect) {
        tiledLayer.setNeedsRedrawIn(rect)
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
        if window != nil { updateContentsScale() }
    }
    #elseif os(macOS)
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { updateContentsScale() }
    }
    #endif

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
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
#endif
