import STUTiledLayer
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class FractalDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()
    private var maximumIterations: Int = DemoConstants.fractalDefaultMaxIterations
    private var redrawWorkItem: DispatchWorkItem?

    #if os(iOS)
    private let iterationSlider = UISlider()
    private let iterationLabel = UILabel()
    #elseif os(macOS)
    private let iterationSlider = NSSlider()
    private let iterationLabel = NSTextField(labelWithString: "")
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Fractal"

        #if os(iOS)
        view.backgroundColor = .systemBackground
        #endif

        setupTiledScrollView()
        setupControlPanel()
        updateDrawingBlock()
    }

    // MARK: - Setup

    private func setupTiledScrollView() {
        #if os(iOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tiledScrollView)
        tiledScrollView.scrollView.minimumZoomScale = 0.5
        tiledScrollView.scrollView.maximumZoomScale = 10.0
        tiledScrollView.scrollView.delegate = self
        #elseif os(macOS)
        tiledScrollView.frame = view.bounds
        tiledScrollView.autoresizingMask = [.width, .height]
        view.addSubview(tiledScrollView)
        tiledScrollView.scrollView.minMagnification = 0.5
        tiledScrollView.scrollView.maxMagnification = 10.0
        #endif

        tiledScrollView.canvasSize = DemoConstants.fractalCanvasSize
    }

    private func setupControlPanel() {
        #if os(iOS)
        let controlPanel = UIView()
        controlPanel.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.9)
        controlPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlPanel)

        iterationLabel.text = "Iterations: \(maximumIterations)"
        iterationLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        iterationLabel.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationLabel)

        iterationSlider.minimumValue = 10
        iterationSlider.maximumValue = 500
        iterationSlider.value = Float(maximumIterations)
        iterationSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        iterationSlider.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationSlider)

        NSLayoutConstraint.activate([
            controlPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlPanel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            controlPanel.heightAnchor.constraint(equalToConstant: 50),

            iterationLabel.leadingAnchor.constraint(equalTo: controlPanel.leadingAnchor, constant: 16),
            iterationLabel.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),

            iterationSlider.leadingAnchor.constraint(equalTo: iterationLabel.trailingAnchor, constant: 12),
            iterationSlider.trailingAnchor.constraint(equalTo: controlPanel.trailingAnchor, constant: -16),
            iterationSlider.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
        ])
        #elseif os(macOS)
        let controlPanel = NSView()
        controlPanel.wantsLayer = true
        controlPanel.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        controlPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controlPanel)

        iterationLabel.stringValue = "Iterations: \(maximumIterations)"
        iterationLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        iterationLabel.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationLabel)

        iterationSlider.minValue = 10
        iterationSlider.maxValue = 500
        iterationSlider.doubleValue = Double(maximumIterations)
        iterationSlider.target = self
        iterationSlider.action = #selector(sliderValueChanged)
        iterationSlider.isContinuous = true
        iterationSlider.translatesAutoresizingMaskIntoConstraints = false
        controlPanel.addSubview(iterationSlider)

        NSLayoutConstraint.activate([
            controlPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlPanel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controlPanel.heightAnchor.constraint(equalToConstant: 44),

            iterationLabel.leadingAnchor.constraint(equalTo: controlPanel.leadingAnchor, constant: 16),
            iterationLabel.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),

            iterationSlider.leadingAnchor.constraint(equalTo: iterationLabel.trailingAnchor, constant: 12),
            iterationSlider.trailingAnchor.constraint(equalTo: controlPanel.trailingAnchor, constant: -16),
            iterationSlider.centerYAnchor.constraint(equalTo: controlPanel.centerYAnchor),
        ])
        #endif
    }

    // MARK: - Drawing

    private func updateDrawingBlock() {
        let currentMaxIterations = maximumIterations
        let canvasSize = DemoConstants.fractalCanvasSize
        let realMin = DemoConstants.fractalMinRealComponent
        let realMax = DemoConstants.fractalMaxRealComponent
        let imaginaryMin = DemoConstants.fractalMinImaginaryComponent
        let imaginaryMax = DemoConstants.fractalMaxImaginaryComponent

        tiledScrollView.drawingBlock = { context, rect, _ in
            FractalDemoViewController.drawMandelbrot(
                in: context,
                rect: rect,
                canvasSize: canvasSize,
                realRange: realMin...realMax,
                imaginaryRange: imaginaryMin...imaginaryMax,
                maximumIterations: currentMaxIterations
            )
        }
    }

    private static func drawMandelbrot(
        in context: CGContext,
        rect: CGRect,
        canvasSize: CGSize,
        realRange: ClosedRange<Double>,
        imaginaryRange: ClosedRange<Double>,
        maximumIterations: Int
    ) {
        let pixelSize: CGFloat = 2.0
        let startX = Int(floor(rect.minX / pixelSize))
        let endX = Int(ceil(rect.maxX / pixelSize))
        let startY = Int(floor(rect.minY / pixelSize))
        let endY = Int(ceil(rect.maxY / pixelSize))

        let realSpan = realRange.upperBound - realRange.lowerBound
        let imaginarySpan = imaginaryRange.upperBound - imaginaryRange.lowerBound

        for pixelY in startY..<endY {
            for pixelX in startX..<endX {
                let realComponent = realRange.lowerBound
                    + Double(pixelX) * pixelSize / Double(canvasSize.width) * realSpan
                let imaginaryComponent = imaginaryRange.lowerBound
                    + Double(pixelY) * pixelSize / Double(canvasSize.height) * imaginarySpan

                let iteration = mandelbrotIterations(
                    realComponent: realComponent,
                    imaginaryComponent: imaginaryComponent,
                    maximumIterations: maximumIterations
                )

                let color = DemoConstants.colorForFractalIteration(
                    iteration, maximumIterations: maximumIterations
                )
                context.setFillColor(
                    red: color.red, green: color.green, blue: color.blue, alpha: 1
                )
                context.fill(CGRect(
                    x: CGFloat(pixelX) * pixelSize,
                    y: CGFloat(pixelY) * pixelSize,
                    width: pixelSize,
                    height: pixelSize
                ))
            }
        }
    }

    private static func mandelbrotIterations(
        realComponent: Double,
        imaginaryComponent: Double,
        maximumIterations: Int
    ) -> Int {
        var zReal: Double = 0
        var zImaginary: Double = 0
        var iteration = 0

        while iteration < maximumIterations {
            let zRealSquared = zReal * zReal
            let zImaginarySquared = zImaginary * zImaginary
            if zRealSquared + zImaginarySquared > 4 { break }
            zImaginary = 2 * zReal * zImaginary + imaginaryComponent
            zReal = zRealSquared - zImaginarySquared + realComponent
            iteration += 1
        }

        return iteration
    }

    // MARK: - Actions

    @objc private func sliderValueChanged() {
        #if os(iOS)
        maximumIterations = Int(iterationSlider.value)
        iterationLabel.text = "Iterations: \(maximumIterations)"
        #elseif os(macOS)
        maximumIterations = Int(iterationSlider.doubleValue)
        iterationLabel.stringValue = "Iterations: \(maximumIterations)"
        #endif

        // Throttle redraws: cancel pending work, schedule a new one after a short delay.
        // This prevents blocking the main thread on every slider event while the
        // CPU-intensive Mandelbrot computation runs synchronously.
        redrawWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.updateDrawingBlock()
            self?.tiledScrollView.redraw()
        }
        redrawWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
    }
}

// MARK: - UIScrollViewDelegate (iOS zoom support)

#if os(iOS)
extension FractalDemoViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return scrollView.subviews.first
    }
}
#endif
