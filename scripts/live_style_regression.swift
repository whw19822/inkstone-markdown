import AppKit
import Foundation

@main
enum LiveStyleRegression {
    @MainActor
    static func main() {
        let source = """
        # Live title

        Body with **strong**, ==highlight==, and `code`.

        > A quoted paragraph with calm spacing.

        - Bullet item
        - [x] Finished task

        | Feature | Status |
        | --- | --- |
        | Table | Ready |

        ```swift
        let live = true
        ```

        ![Inline image](data:image/svg+xml,%3Csvg%20xmlns=%22http://www.w3.org/2000/svg%22%20width=%2280%22%20height=%2230%22%3E%3Crect%20width=%2280%22%20height=%2230%22%20fill=%22%23282726%22/%3E%3C/svg%3E)
        """
        let snapshot = MarkdownPresentationParser.parse(source)
        let textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 1_200, height: 800))
        textView.isRichText = false
        textView.drawsBackground = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = source
        textView.usesLiveEditing = true
        let bodyRange = (source as NSString).range(of: "Body with")
        textView.setSelectedRange(NSRange(location: bodyRange.location, length: 0))

        LiveMarkdownStyler.apply(
            snapshot,
            to: textView,
            selection: textView.selectedRange(),
            fontSize: 16,
            typeface: .system,
            lineHeight: 1.55,
            baseURL: nil
        )

        guard let storage = textView.textStorage else { fatalError("Missing text storage") }
        precondition(abs(textView.textContainerInset.width - 200) < 0.5, "Live canvas was not capped at 800 pt")

        let headingRange = (source as NSString).range(of: "Live title")
        let headingFont = storage.attribute(.font, at: headingRange.location, effectiveRange: nil) as? NSFont
        precondition((headingFont?.pointSize ?? 0) > 34, "Heading hierarchy was not applied")

        let strongMarker = (source as NSString).range(of: "**")
        let markerFont = storage.attribute(.font, at: strongMarker.location, effectiveRange: nil) as? NSFont
        precondition((markerFont?.pointSize ?? 10) < 1, "Inactive inline marker remained visible")

        let highlightRange = (source as NSString).range(of: "highlight")
        precondition(storage.attribute(.backgroundColor, at: highlightRange.location, effectiveRange: nil) != nil)

        let blankLineRange = (source as NSString).range(of: "\n\n")
        let blankLineFont = storage.attribute(.font, at: blankLineRange.location + 1, effectiveRange: nil) as? NSFont
        precondition((blankLineFont?.pointSize ?? 10) < 1, "Structural blank line was not collapsed")

        let bulletRange = (source as NSString).range(of: "- Bullet")
        let taskRange = (source as NSString).range(of: "- [x]")
        guard let table = snapshot.tables.first else { fatalError("Table was not parsed") }
        guard let image = snapshot.images.first else { fatalError("Inline data image was not parsed") }
        precondition(textView.presentationDecorations.contains { decoration in
            decoration.range.location == bulletRange.location && {
                if case .bullet = decoration.kind { return true }
                return false
            }()
        }, "Bullet drawing was not retained")
        precondition(textView.presentationDecorations.contains { decoration in
            decoration.range.location == taskRange.location && {
                if case .task(true) = decoration.kind { return true }
                return false
            }()
        }, "Task drawing was not retained")
        precondition(textView.presentationDecorations.contains { decoration in
            decoration.range == table.range && {
                if case .renderedBlock = decoration.kind { return true }
                return false
            }()
        }, "Table drawing was not retained")
        precondition(textView.presentationDecorations.contains { decoration in
            if case .quote = decoration.kind { return true }
            return false
        }, "Quote panel drawing was not retained")
        precondition(textView.presentationDecorations.contains { decoration in
            if case .code = decoration.kind { return true }
            return false
        }, "Code panel drawing was not retained")
        guard let imageBlock = textView.presentationDecorations.compactMap({ decoration -> MarkdownRenderedBlock? in
            guard decoration.range == image.range else { return nil }
            if case let .renderedBlock(block) = decoration.kind { return block }
            return nil
        }).first else {
            fatalError("Inline data image was not presented")
        }
        precondition(imageBlock.size.height < 60, "Inline SVG fell back to the missing-image placeholder")

        if let capturePath = ProcessInfo.processInfo.environment["INKSTONE_CAPTURE"] {
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
            let contentHeight = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 800
            textView.setFrameSize(NSSize(width: 1_200, height: max(800, contentHeight + 140)))
            textView.layoutSubtreeIfNeeded()
            textView.layoutManager?.ensureLayout(for: textView.textContainer!)
            guard let bitmap = textView.bitmapImageRepForCachingDisplay(in: textView.bounds) else {
                fatalError("Could not create visual regression bitmap")
            }
            textView.cacheDisplay(in: textView.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                fatalError("Could not encode visual regression bitmap")
            }
            try! data.write(to: URL(fileURLWithPath: capturePath), options: .atomic)
        }
        print("Live style regression passed")
    }
}
