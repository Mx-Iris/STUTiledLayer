import CoreGraphics
import Foundation

enum DemoConstants {
    // MARK: - Grid Demo
    static let gridCanvasSize = CGSize(width: 10_000, height: 10_000)
    static let gridCellSize: CGFloat = 100

    // MARK: - Text Demo
    static let textCanvasWidth: CGFloat = 375
    static let textCanvasHeight: CGFloat = 50_000
    static let textBodyFontSize: CGFloat = 16
    static let textHeadingFontSize: CGFloat = 24

    // MARK: - Fractal Demo
    static let fractalCanvasSize = CGSize(width: 2000, height: 2000)
    static let fractalDefaultMaxIterations: Int = 100
    static let fractalMinRealComponent: Double = -2.5
    static let fractalMaxRealComponent: Double = 1.0
    static let fractalMinImaginaryComponent: Double = -1.25
    static let fractalMaxImaginaryComponent: Double = 1.25

    // MARK: - Redraw Demo
    static let redrawCanvasSize = CGSize(width: 2000, height: 2000)
    static let redrawCellSize: CGFloat = 200
    static let clockUpdateInterval: TimeInterval = 1.0

    // MARK: - Tile Size Demo
    static let tileSizeCanvasSize = CGSize(width: 5000, height: 5000)
    static let tileSizeCellSize: CGFloat = 80

    // MARK: - Compare Demo
    static let compareCanvasSize = CGSize(width: 5000, height: 5000)

    // MARK: - Color Utilities

    static func colorForGridCell(row: Int, column: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let hue = CGFloat((row * 67 + column * 37) % 360) / 360.0
        let saturation: CGFloat = 0.7
        let brightness: CGFloat = 0.85
        return hsvToRGB(hue: hue, saturation: saturation, brightness: brightness)
    }

    static func hsvToRGB(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let chroma = brightness * saturation
        let hueSegment = hue * 6.0
        let intermediateValue = chroma * (1 - abs(hueSegment.truncatingRemainder(dividingBy: 2) - 1))
        let matchValue = brightness - chroma

        let (redComponent, greenComponent, blueComponent): (CGFloat, CGFloat, CGFloat)
        switch Int(hueSegment) % 6 {
        case 0: (redComponent, greenComponent, blueComponent) = (chroma, intermediateValue, 0)
        case 1: (redComponent, greenComponent, blueComponent) = (intermediateValue, chroma, 0)
        case 2: (redComponent, greenComponent, blueComponent) = (0, chroma, intermediateValue)
        case 3: (redComponent, greenComponent, blueComponent) = (0, intermediateValue, chroma)
        case 4: (redComponent, greenComponent, blueComponent) = (intermediateValue, 0, chroma)
        default: (redComponent, greenComponent, blueComponent) = (chroma, 0, intermediateValue)
        }
        return (red: redComponent + matchValue, green: greenComponent + matchValue, blue: blueComponent + matchValue)
    }

    static func colorForFractalIteration(_ iteration: Int, maximumIterations: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        if iteration >= maximumIterations {
            return (red: 0, green: 0, blue: 0)
        }
        let normalizedValue = CGFloat(iteration) / CGFloat(maximumIterations)
        let angle = normalizedValue * .pi * 2
        return (
            red: 0.5 + 0.5 * cos(angle),
            green: 0.5 + 0.5 * cos(angle + .pi * 2 / 3),
            blue: 0.5 + 0.5 * cos(angle + .pi * 4 / 3)
        )
    }
}
