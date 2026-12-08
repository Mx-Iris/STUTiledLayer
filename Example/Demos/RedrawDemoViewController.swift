import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class RedrawDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()
    private var tapCountsByCell: [String: Int] = [:]
    /// How many times each cell was asked to redraw. Counted when the redraw is requested rather
    /// than in the drawing block: a cell that crosses a tile boundary is drawn once per tile, which
    /// would count one request several times and show a different number in each tile.
    private var redrawCountsByCell: [String: Int] = [:]
    private let cellStateLock = NSLock()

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

                // Read cell state under lock (drawingBlock is called concurrently)
                cellStateLock.lock()
                let redrawCount = redrawCountsByCell[cellKey] ?? 0
                let tapCount = tapCountsByCell[cellKey] ?? 0
                cellStateLock.unlock()
                let isClockCell = clockCellPositions.contains { $0.row == row && $0.column == column }

                // Fill cell background based on state
                if tapCount > 0 {
                    let intensity = min(CGFloat(tapCount) * 0.15, 1.0)
                    context.setFillColor(
                        red: 0.9,
                        green: 0.3 * (1 - intensity),
                        blue: 0.2 * (1 - intensity),
                        alpha: 1
                    )
                } else if isClockCell {
                    context.setFillColor(red: 0.15, green: 0.25, blue: 0.45, alpha: 1)
                } else {
                    context.setFillColor(red: 0.18, green: 0.18, blue: 0.20, alpha: 1)
                }
                context.fill(cellRect)

                // Draw cell border
                context.setStrokeColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1)
                context.setLineWidth(1)
                context.stroke(cellRect)

                // Build text lines for the cell
                var lines: [String] = []
                if isClockCell {
                    lines.append(dateFormatter.string(from: Date()))
                }
                if tapCount > 0 {
                    lines.append("Taps: \(tapCount)")
                }
                lines.append("Redraws: \(redrawCount)")
                lines.append("(\(row),\(column))")

                // Draw text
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

    // MARK: - Tap / Click Handling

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
        cellStateLock.lock()
        tapCountsByCell[cellKey] = (tapCountsByCell[cellKey] ?? 0) + 1
        cellStateLock.unlock()
        requestRedrawOfCell(row: row, column: column)
    }

    private func requestRedrawOfCell(row: Int, column: Int) {
        let cellSize = DemoConstants.redrawCellSize
        cellStateLock.lock()
        redrawCountsByCell["\(row),\(column)", default: 0] += 1
        cellStateLock.unlock()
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
        clockTimer = Timer.scheduledTimer(
            withTimeInterval: DemoConstants.clockUpdateInterval,
            repeats: true
        ) { [weak self] _ in
            self?.updateClockCells()
        }
    }

    private func updateClockCells() {
        for position in clockCellPositions {
            requestRedrawOfCell(row: position.row, column: position.column)
        }
    }
}
