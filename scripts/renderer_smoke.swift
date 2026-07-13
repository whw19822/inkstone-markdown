import Foundation

struct MarkdownHeading: Identifiable, Equatable {
    let id: String
    let level: Int
    let title: String
    let sourceRange: NSRange
}

@main
enum RendererSmokeTest {
    static func main() {
        let source = """
        # Hello World

        - [x] Shipped
        - [ ] Polish

        | Name | State |
        | :--- | ---: |
        | Inkstone | **Ready** |

        ```swift
        let value = "<tag>"
        ```
        """
        let result = MarkdownRenderer.render(source)
        precondition(result.headings.map(\.title) == ["Hello World"])
        precondition(result.html.contains("<h1 id=\"hello-world\" data-source-location=\"0\">"))
        precondition(result.html.contains("class=\"scroll-anchor-end\" data-source-location="))
        precondition(result.html.contains("type=\"checkbox\" disabled checked"))
        precondition(result.html.contains("text-align:right"))
        precondition(result.html.contains("<strong>Ready</strong>"))
        precondition(result.html.contains("&lt;tag&gt;"))
        precondition(MarkdownRenderer.exportDocument(title: "Note", body: result.html).contains("<!doctype html>"))
        print("Renderer smoke test passed")
    }
}
