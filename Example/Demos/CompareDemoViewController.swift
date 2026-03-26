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
            self, selector: #selector(stuScrollViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: stuScrollView.scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(catScrollViewDidScroll(_:)),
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
        let text = String(format: "STU first frame: %.1f ms  |  CATiledLayer first frame: %.1f ms",
                          stuTimeMilliseconds, catTimeMilliseconds)
        #if os(iOS)
        statsLabel.text = text
        #elseif os(macOS)
        statsLabel.stringValue = text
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
