// Copyright 2026 Mx-Iris

// Benchmarks STUTiledLayer with a spreadsheet-like workload: a white background, cell borders and
// lines of text in every cell. Run it through `Scripts/run-benchmark.sh`, which builds the Release
// framework and compiles this file against it.
//
// Arguments (all optional): `modes=automatic,small,medium,large` and `workloads=light,heavy`
// restrict the configurations that run. All timings are main-thread wall-clock times in
// milliseconds. The layers are not attached to a window, so the cost of handing tile images to the
// render server is not measured.

import AppKit
import CoreText
import Darwin
import STUTiledLayer

let viewportSize = CGSize(width: 1600, height: 1000)
let contentSize = CGSize(width: 1600, height: 400_000)
let displayScale: CGFloat = 2
let frameInterval = 1.0 / 120
let scrollSpeeds: [CGFloat] = [1_500, 5_000, 15_000] // Points per second.
let scrollDuration = 3.0
let allTileSizeModes: [(name: String, mode: STUTiledLayer.TileSizeMode)] = [
    ("automatic", .automatic), ("small", .small), ("medium", .medium), ("large", .large),
]
let allWorkloads: [(name: String, description: String, repetitions: Int)] = [
    ("light", "one text line per cell", 1),
    ("heavy", "twenty text lines per cell", 20),
]

// MARK: - Workload

final class GridWorkload: @unchecked Sendable {
    static let cellSize = CGSize(width: 96, height: 24)

    private let lines: [CTLine]
    private let repetitions: Int
    private let counterLock = NSLock()
    private var synchronousArea: Double = 0
    private var prerenderArea: Double = 0
    private var synchronousDrawCount = 0
    private var prerenderDrawCount = 0

    init(repetitions: Int) {
        self.repetitions = repetitions
        let font = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        let textColor = CGColor(gray: 0.1, alpha: 1)
        lines = (0 ..< 256).map { index in
            let attributes = [kCTFontAttributeName as NSAttributedString.Key: font,
                              kCTForegroundColorAttributeName as NSAttributedString.Key: textColor]
                as [NSAttributedString.Key: Any]
            let string = NSAttributedString(string: "Item \(index * 7919 % 100_000)", attributes: attributes)
            return CTLineCreateWithAttributedString(string)
        }
    }

    func resetCounters() {
        counterLock.withLock {
            synchronousArea = 0
            prerenderArea = 0
            synchronousDrawCount = 0
            prerenderDrawCount = 0
        }
    }

    /// Drawn area in square points and number of drawing calls, split by who drew: the main thread
    /// during display (directly or through dispatch_apply), or a background prerender task.
    var counters: (synchronousArea: Double, prerenderArea: Double, synchronousDrawCount: Int, prerenderDrawCount: Int) {
        counterLock.withLock { (synchronousArea, prerenderArea, synchronousDrawCount, prerenderDrawCount) }
    }

    func draw(in context: CGContext, rectangle: CGRect) {
        let area = Double(rectangle.width * rectangle.height)
        let isPrerender = qos_class_self() == QOS_CLASS_USER_INITIATED
        counterLock.withLock {
            if isPrerender {
                prerenderArea += area
                prerenderDrawCount += 1
            } else {
                synchronousArea += area
                synchronousDrawCount += 1
            }
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rectangle)
        context.setStrokeColor(CGColor(gray: 0.8, alpha: 1))
        context.setLineWidth(0.5)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        let cellSize = Self.cellSize
        let firstColumn = Int(rectangle.minX / cellSize.width)
        let lastColumn = Int((rectangle.maxX - 1) / cellSize.width)
        let firstRow = Int(rectangle.minY / cellSize.height)
        let lastRow = Int((rectangle.maxY - 1) / cellSize.height)
        for row in firstRow ... lastRow {
            for column in firstColumn ... lastColumn {
                let cellRectangle = CGRect(x: CGFloat(column) * cellSize.width, y: CGFloat(row) * cellSize.height,
                                           width: cellSize.width, height: cellSize.height)
                context.stroke(cellRectangle)
                for _ in 0 ..< repetitions {
                    context.textPosition = CGPoint(x: cellRectangle.minX + 4, y: cellRectangle.minY + 17)
                    CTLineDraw(lines[(row * 31 + column) % lines.count], context)
                }
            }
        }
    }
}

// MARK: - Helpers

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

func milliseconds(_ body: () -> Void) -> Double {
    let start = now()
    body()
    return (now() - start) * 1000
}

func percentile(_ values: [Double], _ fraction: Double) -> Double {
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * fraction))]
}

func physicalFootprintInMegabytes() -> Double {
    var information = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &information) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Double(information.phys_footprint) / 1_048_576 : -1
}

func format(_ value: Double) -> String { String(format: "%7.2f", value) }

/// Runs the main run loop, so that blocks dispatched to the main queue (for example prerender
/// completions) execute between frames, as they would in an app.
func runMainRunLoop(for duration: Double) {
    guard duration > 0 else { return }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: duration))
}

/// Moves the scroll root without implicit animations.
func setScrollOffset(_ offset: CGFloat, of rootLayer: CALayer) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    rootLayer.bounds.origin.y = offset
    CATransaction.commit()
}

func layoutAndDisplay(_ tiledLayer: STUTiledLayer) {
    tiledLayer.layoutIfNeeded()
    if tiledLayer.needsDisplay() { tiledLayer.display() }
    // Layers outside a window are not committed by the run loop; an uncommitted implicit
    // transaction would keep every changed layer and its image alive.
    CATransaction.flush()
}

struct Stage {
    let rootLayer = CALayer()
    let tiledLayer = STUTiledLayer()

    init(mode: STUTiledLayer.TileSizeMode, workload: GridWorkload) {
        rootLayer.bounds = CGRect(origin: .zero, size: viewportSize)
        tiledLayer.contentsScale = displayScale
        tiledLayer.tileSizeMode = mode
        tiledLayer.frame = CGRect(origin: .zero, size: contentSize)
        tiledLayer.drawingBlock = { context, rectangle, _ in workload.draw(in: context, rectangle: rectangle) }
        rootLayer.addSublayer(tiledLayer)
    }

    /// The size of the largest displayed tile, in points.
    var tileSize: CGSize {
        (tiledLayer.sublayers ?? []).filter { $0.contents != nil }
            .map(\.bounds.size).max { $0.width * $0.height < $1.width * $1.height } ?? .zero
    }
}

// MARK: - Scenarios

func measureFirstDisplay(mode: STUTiledLayer.TileSizeMode, workload: GridWorkload) {
    var durations: [Double] = []
    var tileSize = CGSize.zero
    for _ in 0 ..< 5 {
        // Prerendering that the previous layer started would otherwise compete with this display.
        runMainRunLoop(for: 0.5)
        autoreleasepool {
            let stage = Stage(mode: mode, workload: workload)
            durations.append(milliseconds { layoutAndDisplay(stage.tiledLayer) })
            tileSize = stage.tileSize
        }
    }
    print("Tile size: \(Int(tileSize.width))x\(Int(tileSize.height)) pt")
    print("First display: median \(format(percentile(durations, 0.5))) ms, max \(format(durations.max()!)) ms")
}

func measureScrolling(mode: STUTiledLayer.TileSizeMode, workload: GridWorkload, speed: CGFloat) {
    autoreleasepool {
        let stage = Stage(mode: mode, workload: workload)
        layoutAndDisplay(stage.tiledLayer)
        runMainRunLoop(for: 0.5) // Let the first prerender settle, as in an idle window.
        workload.resetCounters()
        let footprintBefore = physicalFootprintInMegabytes()
        var frameDurations: [Double] = []
        var offset: CGFloat = 0
        let frameCount = Int(scrollDuration / frameInterval)
        for _ in 0 ..< frameCount {
            let frameStart = now()
            offset += speed * CGFloat(frameInterval)
            if offset > contentSize.height - viewportSize.height { offset = 0 }
            autoreleasepool {
                frameDurations.append(milliseconds {
                    setScrollOffset(offset, of: stage.rootLayer)
                    layoutAndDisplay(stage.tiledLayer)
                })
            }
            runMainRunLoop(for: frameStart + frameInterval - now())
        }
        let counters = workload.counters
        let screenArea = Double(viewportSize.width * viewportSize.height)
        print("Scroll \(Int(speed)) pt/s: frame p50 \(format(percentile(frameDurations, 0.5))) "
            + "p95 \(format(percentile(frameDurations, 0.95))) max \(format(frameDurations.max()!)) ms; "
            + "frames over 8.3 ms: \(frameDurations.filter { $0 > 1000 * frameInterval }.count)/\(frameCount), "
            + "over 16.7 ms: \(frameDurations.filter { $0 > 2000 * frameInterval }.count); "
            + "drawn synchronously \(String(format: "%.1f", counters.synchronousArea / screenArea)) screens "
            + "(\(counters.synchronousDrawCount) calls), "
            + "prerendered \(String(format: "%.1f", counters.prerenderArea / screenArea)) screens "
            + "(\(counters.prerenderDrawCount) calls); "
            + "footprint while scrolling \(Int(footprintBefore)) -> \(Int(physicalFootprintInMegabytes())) MB")
    }
}

func measureCellEdits(mode: STUTiledLayer.TileSizeMode, workload: GridWorkload) {
    autoreleasepool {
        let stage = Stage(mode: mode, workload: workload)
        layoutAndDisplay(stage.tiledLayer)
        runMainRunLoop(for: 0.5)
        workload.resetCounters()
        var editDurations: [Double] = []
        let editCount = 20
        let cellSize = GridWorkload.cellSize
        for editIndex in 0 ..< editCount {
            let cellRectangle = CGRect(x: CGFloat(editIndex % 10) * cellSize.width,
                                       y: CGFloat(10 + editIndex) * cellSize.height,
                                       width: cellSize.width, height: cellSize.height)
            autoreleasepool {
                editDurations.append(milliseconds {
                    stage.tiledLayer.setNeedsRedrawIn(cellRectangle)
                    layoutAndDisplay(stage.tiledLayer)
                })
            }
        }
        let counters = workload.counters
        let cellArea = Double(cellSize.width * cellSize.height)
        let redrawnCellsPerEdit = (counters.synchronousArea + counters.prerenderArea) / Double(editCount) / cellArea
        print("Edit one cell: median \(format(percentile(editDurations, 0.5))) ms, "
            + "max \(format(editDurations.max()!)) ms; redrawn area per edit \(String(format: "%.1f", redrawnCellsPerEdit)) cells")
    }
}

func measureBaseline(workload: GridWorkload) {
    autoreleasepool {
        let pixelWidth = Int(viewportSize.width * displayScale)
        let pixelHeight = Int(viewportSize.height * displayScale)
        let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                    | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.concatenate(CGAffineTransform(a: displayScale, b: 0, c: 0, d: -displayScale,
                                              tx: 0, ty: CGFloat(pixelHeight)))
        let durations = (0 ..< 5).map { _ in
            milliseconds { workload.draw(in: context, rectangle: CGRect(origin: .zero, size: viewportSize)) }
        }
        print("Baseline: drawing one viewport on one thread takes \(format(percentile(durations, 0.5))) ms\n")
    }
}

// MARK: - Run

func requestedNames(for key: String) -> Set<String>? {
    let prefix = key + "="
    guard let argument = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix(prefix) }) else { return nil }
    return Set(argument.dropFirst(prefix.count).split(separator: ",").map(String.init))
}

let requestedModes = requestedNames(for: "modes")
let requestedWorkloads = requestedNames(for: "workloads")

_ = NSApplication.shared
let screenDescription = NSScreen.main.map {
    "\(Int($0.frame.width))x\(Int($0.frame.height)) pt @\($0.backingScaleFactor)x"
} ?? "none"
print("Screen: \(screenDescription), viewport \(Int(viewportSize.width))x\(Int(viewportSize.height)) pt "
    + "@\(Int(displayScale))x, \(ProcessInfo.processInfo.activeProcessorCount) cores; "
    + "footprint at start \(Int(physicalFootprintInMegabytes())) MB\n")

for (workloadName, workloadDescription, repetitions) in allWorkloads
where requestedWorkloads?.contains(workloadName) ?? true {
    print("######## Workload: \(workloadName) (\(workloadDescription))")
    let workload = GridWorkload(repetitions: repetitions)
    measureBaseline(workload: workload)
    for (modeName, mode) in allTileSizeModes where requestedModes?.contains(modeName) ?? true {
        print("== Tile size mode: \(modeName)")
        measureFirstDisplay(mode: mode, workload: workload)
        for speed in scrollSpeeds {
            measureScrolling(mode: mode, workload: workload, speed: speed)
        }
        measureCellEdits(mode: mode, workload: workload)
        CATransaction.flush()
        runMainRunLoop(for: 0.3) // Let abandoned prerender tasks finish before measuring what is left.
        print("Footprint after all layers of this mode are gone: \(Int(physicalFootprintInMegabytes())) MB\n")
    }
}
