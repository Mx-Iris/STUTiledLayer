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

                let color = DemoConstants.colorForGridCell(row: row, column: column)
                context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
                context.fill(cellRect)

                context.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.3)
                context.setLineWidth(0.5)
                context.stroke(cellRect)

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
