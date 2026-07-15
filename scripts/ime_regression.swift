import AppKit
import SwiftUI

@main
struct IMERegression {
    @MainActor
    static func main() async {
        final class TextBox {
            var value = ""
        }

        let box = TextBox()
        var metrics = CursorMetrics.empty
        let editor = MarkdownTextView(
            documentID: UUID(),
            text: Binding(
                get: { box.value },
                set: { box.value = $0 }
            ),
            fontSize: 16,
            typeface: .system,
            lineHeight: 1.55,
            spellCheck: false,
            showLineNumbers: false,
            mode: .live,
            baseURL: nil,
            onMetricsChange: { metrics = $0 }
        )
        let coordinator = MarkdownTextView.Coordinator(parent: editor)
        let textView = EditorTextView(frame: .zero)
        textView.delegate = coordinator
        coordinator.textView = textView

        textView.setMarkedText(
            "ni",
            selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        await flushMainQueue()

        precondition(textView.hasMarkedText(), "Expected an active input-method composition")
        precondition(box.value.isEmpty, "Marked text escaped into the SwiftUI binding before commit")

        textView.insertText("你", replacementRange: textView.markedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        await flushMainQueue()

        precondition(!textView.hasMarkedText(), "The committed candidate remained marked")
        precondition(box.value == "你", "The committed Chinese candidate was not published")
        precondition(metrics.characters == 1, "Cursor metrics were not refreshed after commit")

        textView.usesLiveEditing = true
        textView.string = "- first"
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        textView.insertNewline(nil)
        precondition(textView.string == "- first\n- ", "Bulleted list did not continue")

        textView.string = "1. first"
        textView.setSelectedRange(NSRange(location: 8, length: 0))
        textView.insertNewline(nil)
        precondition(textView.string == "1. first\n2. ", "Numbered list did not increment")

        textView.string = "- [x] done"
        textView.setSelectedRange(NSRange(location: 10, length: 0))
        textView.insertNewline(nil)
        precondition(textView.string == "- [x] done\n- [ ] ", "Task list did not continue unchecked")

        textView.string = "- "
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.insertNewline(nil)
        precondition(textView.string.isEmpty, "Empty list item did not exit the list")
        print("IME regression passed")
    }

    @MainActor
    private static func flushMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}
