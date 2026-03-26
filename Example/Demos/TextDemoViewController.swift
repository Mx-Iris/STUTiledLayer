import STUTiledLayer
import CoreText
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

class TextDemoViewController: PlatformViewController {
    private let tiledScrollView = TiledScrollView()
    private var attributedContent: NSAttributedString?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Text"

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

        let content = TextDemoViewController.generateLongAttributedString()
        attributedContent = content

        let framesetter = CTFramesetterCreateWithAttributedString(content)
        let constraintSize = CGSize(
            width: DemoConstants.textCanvasWidth - 32,
            height: .greatestFiniteMagnitude
        )
        let textSize = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil, constraintSize, nil
        )
        let canvasHeight = max(textSize.height + 64, DemoConstants.textCanvasHeight)

        tiledScrollView.canvasSize = CGSize(
            width: DemoConstants.textCanvasWidth,
            height: canvasHeight
        )

        let capturedContent = content
        let capturedCanvasWidth = DemoConstants.textCanvasWidth
        let capturedCanvasHeight = canvasHeight
        tiledScrollView.drawingBlock = { context, rect, _ in
            TextDemoViewController.drawText(
                capturedContent,
                in: context,
                canvasWidth: capturedCanvasWidth,
                canvasHeight: capturedCanvasHeight
            )
        }
    }

    // MARK: - Content Generation

    private static func generateLongAttributedString() -> NSAttributedString {
        let result = NSMutableAttributedString()

        let bodyParagraphStyle = NSMutableParagraphStyle()
        bodyParagraphStyle.lineSpacing = 4
        bodyParagraphStyle.paragraphSpacing = 12

        let headingParagraphStyle = NSMutableParagraphStyle()
        headingParagraphStyle.paragraphSpacingBefore = 24
        headingParagraphStyle.paragraphSpacing = 8

        #if os(iOS)
        let textColor = UIColor.label
        #elseif os(macOS)
        let textColor = NSColor.labelColor
        #endif

        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: PlatformFont.boldSystemFont(ofSize: DemoConstants.textHeadingFontSize),
            .foregroundColor: textColor,
            .paragraphStyle: headingParagraphStyle,
        ]

        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: PlatformFont.systemFont(ofSize: DemoConstants.textBodyFontSize),
            .foregroundColor: textColor,
            .paragraphStyle: bodyParagraphStyle,
        ]

        let loremIpsumParagraphs = [
            "Lorem ipsum dolor sit amet, consectetur adipiscing elit. Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat.",
            "Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum.",
            "Sed ut perspiciatis unde omnis iste natus error sit voluptatem accusantium doloremque laudantium, totam rem aperiam, eaque ipsa quae ab illo inventore veritatis et quasi architecto beatae vitae dicta sunt explicabo.",
            "Nemo enim ipsam voluptatem quia voluptas sit aspernatur aut odit aut fugit, sed quia consequuntur magni dolores eos qui ratione voluptatem sequi nesciunt.",
            "At vero eos et accusamus et iusto odio dignissimos ducimus qui blanditiis praesentium voluptatum deleniti atque corrupti quos dolores et quas molestias excepturi sint occaecati cupiditate non provident.",
        ]

        for chapterIndex in 1...80 {
            let heading = NSAttributedString(
                string: "Chapter \(chapterIndex)\n",
                attributes: headingAttributes
            )
            result.append(heading)

            for paragraphText in loremIpsumParagraphs {
                let body = NSAttributedString(
                    string: paragraphText + "\n\n",
                    attributes: bodyAttributes
                )
                result.append(body)
            }
        }

        return result
    }

    // MARK: - Drawing

    private static func drawText(
        _ attributedString: NSAttributedString,
        in context: CGContext,
        canvasWidth: CGFloat,
        canvasHeight: CGFloat
    ) {
        let margin: CGFloat = 16
        let textWidth = canvasWidth - margin * 2

        // Fill background
        #if os(iOS)
        let backgroundColor = UIColor.systemBackground.cgColor
        #elseif os(macOS)
        let backgroundColor = NSColor.windowBackgroundColor.cgColor
        #endif
        context.setFillColor(backgroundColor)
        context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))

        // CoreText draws in a bottom-left origin coordinate system, but
        // STUTiledLayer provides a top-left origin on iOS. Flip for CoreText.
        context.saveGState()
        context.translateBy(x: margin, y: canvasHeight)
        context.scaleBy(x: 1, y: -1)

        let framesetter = CTFramesetterCreateWithAttributedString(attributedString)
        let framePath = CGPath(
            rect: CGRect(x: 0, y: 0, width: textWidth, height: canvasHeight - margin * 2),
            transform: nil
        )
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRange(location: 0, length: 0), framePath, nil
        )
        CTFrameDraw(frame, context)

        context.restoreGState()
    }
}
