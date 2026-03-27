import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class TileSizeDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()

    #if os(iOS)
    private let modeSegmentedControl = UISegmentedControl(items: ["Auto", "Small", "Medium", "Large", "Custom"])
    private let widthSlider = UISlider()
    private let heightSlider = UISlider()
    private let widthLabel = UILabel()
    private let heightLabel = UILabel()
    private let infoLabel = UILabel()
    private let sliderContainer = UIView()
    #elseif os(macOS)
    private let modeSegmentedControl = NSSegmentedControl(
        labels: ["Auto", "Small", "Medium", "Large", "Custom"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let widthSlider = NSSlider(value: 200, minValue: 32, maxValue: 1024, target: nil, action: nil)
    private let heightSlider = NSSlider(value: 200, minValue: 32, maxValue: 1024, target: nil, action: nil)
    private let widthLabel = NSTextField(labelWithString: "")
    private let heightLabel = NSTextField(labelWithString: "")
    private let infoLabel = NSTextField(labelWithString: "")
    private let sliderContainer = NSView()
    #endif

    private var customWidth: CGFloat = 200
    private var customHeight: CGFloat = 200

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Tile Size"
        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif
        setupLayout()
        setupTiledScrollView()
        applySelectedMode()
    }

    // MARK: - Tiled scroll view

    private func setupTiledScrollView() {
        tiledScrollView.canvasSize = DemoConstants.tileSizeCanvasSize
        tiledScrollView.drawingBlock = { context, rect, _ in
            TileSizeDemoViewController.drawContent(in: context, rect: rect)
        }
    }

    private static func drawContent(in context: CGContext, rect: CGRect) {
        let cellSize = DemoConstants.tileSizeCellSize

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
                context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 0.4)
                context.fill(cellRect)
                context.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.15)
                context.setLineWidth(0.5)
                context.stroke(cellRect)
            }
        }

        // Draw tile boundary as a prominent colored outline so users can see the tile grid.
        context.setStrokeColor(red: 1, green: 0.2, blue: 0.2, alpha: 0.9)
        context.setLineWidth(2)
        context.stroke(rect.insetBy(dx: 1, dy: 1))
    }

    // MARK: - Mode switching

    private func applySelectedMode() {
        #if os(iOS)
        let selectedIndex = modeSegmentedControl.selectedSegmentIndex
        #elseif os(macOS)
        let selectedIndex = modeSegmentedControl.selectedSegment
        #endif

        let mode: STUTiledLayer.TileSizeMode
        switch selectedIndex {
        case 0: mode = .automatic
        case 1: mode = .small
        case 2: mode = .medium
        case 3: mode = .large
        case 4: mode = .custom
        default: mode = .automatic
        }

        let isCustom = (mode == .custom)
        sliderContainer.isHidden = !isCustom

        if isCustom {
            tiledScrollView.customTileSize = CGSize(width: customWidth, height: customHeight)
        }
        tiledScrollView.tileSizeMode = mode
        tiledScrollView.redraw()
        updateInfoLabel()
    }

    @objc private func modeChanged() {
        applySelectedMode()
    }

    @objc private func sliderChanged() {
        #if os(iOS)
        customWidth = CGFloat(widthSlider.value)
        customHeight = CGFloat(heightSlider.value)
        #elseif os(macOS)
        customWidth = CGFloat(widthSlider.doubleValue)
        customHeight = CGFloat(heightSlider.doubleValue)
        #endif
        updateSliderLabels()
        tiledScrollView.customTileSize = CGSize(width: customWidth, height: customHeight)
        tiledScrollView.redraw()
        updateInfoLabel()
    }

    private func updateSliderLabels() {
        let widthText = String(format: "W: %.0f pt", customWidth)
        let heightText = String(format: "H: %.0f pt", customHeight)
        #if os(iOS)
        widthLabel.text = widthText
        heightLabel.text = heightText
        #elseif os(macOS)
        widthLabel.stringValue = widthText
        heightLabel.stringValue = heightText
        #endif
    }

    private func updateInfoLabel() {
        #if os(iOS)
        let selectedIndex = modeSegmentedControl.selectedSegmentIndex
        #elseif os(macOS)
        let selectedIndex = modeSegmentedControl.selectedSegment
        #endif

        let description: String
        switch selectedIndex {
        case 0: description = "Automatic — wide tiles optimized for vertical scrolling"
        case 1: description = "Small — 128×128 pt square tiles"
        case 2: description = "Medium — 256×256 pt square tiles"
        case 3: description = "Large — 512×512 pt square tiles"
        case 4: description = String(format: "Custom — %.0f×%.0f pt tiles", customWidth, customHeight)
        default: description = ""
        }
        #if os(iOS)
        infoLabel.text = description
        #elseif os(macOS)
        infoLabel.stringValue = description
        #endif
    }

    // MARK: - Layout

    private func setupLayout() {
        #if os(iOS)
        setupLayoutiOS()
        #elseif os(macOS)
        setupLayoutmacOS()
        #endif
    }

    #if os(iOS)
    private func setupLayoutiOS() {
        modeSegmentedControl.selectedSegmentIndex = 0
        modeSegmentedControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeSegmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeSegmentedControl)

        infoLabel.font = UIFont.systemFont(ofSize: 12)
        infoLabel.textColor = .secondaryLabel
        infoLabel.textAlignment = .center
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(infoLabel)

        sliderContainer.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.isHidden = true
        view.addSubview(sliderContainer)

        widthLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        widthLabel.textColor = .label
        widthLabel.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(widthLabel)

        widthSlider.minimumValue = 32
        widthSlider.maximumValue = 1024
        widthSlider.value = Float(customWidth)
        widthSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        widthSlider.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(widthSlider)

        heightLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        heightLabel.textColor = .label
        heightLabel.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(heightLabel)

        heightSlider.minimumValue = 32
        heightSlider.maximumValue = 1024
        heightSlider.value = Float(customHeight)
        heightSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        heightSlider.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(heightSlider)

        tiledScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tiledScrollView)

        NSLayoutConstraint.activate([
            modeSegmentedControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            modeSegmentedControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            infoLabel.topAnchor.constraint(equalTo: modeSegmentedControl.bottomAnchor, constant: 4),
            infoLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            infoLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            sliderContainer.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 4),
            sliderContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            sliderContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            widthLabel.topAnchor.constraint(equalTo: sliderContainer.topAnchor),
            widthLabel.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            widthLabel.widthAnchor.constraint(equalToConstant: 70),

            widthSlider.centerYAnchor.constraint(equalTo: widthLabel.centerYAnchor),
            widthSlider.leadingAnchor.constraint(equalTo: widthLabel.trailingAnchor, constant: 4),
            widthSlider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),

            heightLabel.topAnchor.constraint(equalTo: widthLabel.bottomAnchor, constant: 4),
            heightLabel.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            heightLabel.widthAnchor.constraint(equalToConstant: 70),

            heightSlider.centerYAnchor.constraint(equalTo: heightLabel.centerYAnchor),
            heightSlider.leadingAnchor.constraint(equalTo: heightLabel.trailingAnchor, constant: 4),
            heightSlider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),

            sliderContainer.bottomAnchor.constraint(equalTo: heightLabel.bottomAnchor),

            tiledScrollView.topAnchor.constraint(equalTo: sliderContainer.bottomAnchor, constant: 8),
            tiledScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tiledScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tiledScrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        updateSliderLabels()
    }
    #endif

    #if os(macOS)
    private func setupLayoutmacOS() {
        modeSegmentedControl.selectedSegment = 0
        modeSegmentedControl.target = self
        modeSegmentedControl.action = #selector(modeChanged)
        modeSegmentedControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeSegmentedControl)

        infoLabel.font = NSFont.systemFont(ofSize: 12)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.alignment = .center
        infoLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(infoLabel)

        sliderContainer.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.isHidden = true
        view.addSubview(sliderContainer)

        widthLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        widthLabel.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(widthLabel)

        widthSlider.target = self
        widthSlider.action = #selector(sliderChanged)
        widthSlider.isContinuous = true
        widthSlider.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(widthSlider)

        heightLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        heightLabel.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(heightLabel)

        heightSlider.target = self
        heightSlider.action = #selector(sliderChanged)
        heightSlider.isContinuous = true
        heightSlider.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.addSubview(heightSlider)

        tiledScrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tiledScrollView)

        NSLayoutConstraint.activate([
            modeSegmentedControl.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            modeSegmentedControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            infoLabel.topAnchor.constraint(equalTo: modeSegmentedControl.bottomAnchor, constant: 4),
            infoLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            infoLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            sliderContainer.topAnchor.constraint(equalTo: infoLabel.bottomAnchor, constant: 4),
            sliderContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            sliderContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            widthLabel.topAnchor.constraint(equalTo: sliderContainer.topAnchor),
            widthLabel.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            widthLabel.widthAnchor.constraint(equalToConstant: 70),

            widthSlider.centerYAnchor.constraint(equalTo: widthLabel.centerYAnchor),
            widthSlider.leadingAnchor.constraint(equalTo: widthLabel.trailingAnchor, constant: 4),
            widthSlider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),

            heightLabel.topAnchor.constraint(equalTo: widthLabel.bottomAnchor, constant: 4),
            heightLabel.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            heightLabel.widthAnchor.constraint(equalToConstant: 70),

            heightSlider.centerYAnchor.constraint(equalTo: heightLabel.centerYAnchor),
            heightSlider.leadingAnchor.constraint(equalTo: heightLabel.trailingAnchor, constant: 4),
            heightSlider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),

            sliderContainer.bottomAnchor.constraint(equalTo: heightLabel.bottomAnchor),

            tiledScrollView.topAnchor.constraint(equalTo: sliderContainer.bottomAnchor, constant: 8),
            tiledScrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tiledScrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tiledScrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        updateSliderLabels()
    }
    #endif
}
