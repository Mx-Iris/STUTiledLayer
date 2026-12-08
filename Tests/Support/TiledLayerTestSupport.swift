import AppKit
import STUTiledLayer
import Testing

// Shared fixtures for tests that compare tiled rendering with a complete redraw.

final class DrawingRecorder: @unchecked Sendable {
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

    /// The rectangles passed to the drawing block since the last image replacement.
    var drawnRectangles: [CGRect] {
        accessQueue.sync { drawingRectangles }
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
func makeLayer(size: CGSize, recorder: DrawingRecorder, scale: CGFloat = 1,
               tileSize: CGSize = CGSize(width: 64, height: 64)) -> STUTiledLayer {
    let layer = STUTiledLayer()
    layer.contentsScale = scale
    layer.tileSizeMode = .custom
    layer.customTileSize = tileSize
    layer.bounds = CGRect(origin: .zero, size: size)
    layer.drawingBlock = { context, rectangle, _ in
        recorder.draw(in: rectangle, context: context)
    }
    return layer
}

@MainActor
func renderedPixels(of layer: STUTiledLayer) throws -> Data {
    layer.layoutIfNeeded()
    layer.display()
    let context = try bitmapContext(size: CGSize(width: layer.bounds.width * layer.contentsScale,
                                               height: layer.bounds.height * layer.contentsScale))
    context.scaleBy(x: layer.contentsScale, y: layer.contentsScale)
    layer.render(in: context)
    let bytes = try #require(context.data)
    return Data(bytes: bytes, count: context.bytesPerRow * context.height)
}

func bitmapContext(size: CGSize) throws -> CGContext {
    try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                           bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4,
                           space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
}

func patternedImage(size: CGSize, scale: CGFloat = 1, alpha: CGFloat = 1) throws -> CGImage {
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

func movedImage(_ originalImage: CGImage, sourceRectangle: CGRect,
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

func drawUprightImage(_ image: CGImage, in context: CGContext, scale: CGFloat = 1) {
    context.saveGState()
    context.translateBy(x: 0, y: CGFloat(image.height) / scale)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    context.restoreGState()
}
