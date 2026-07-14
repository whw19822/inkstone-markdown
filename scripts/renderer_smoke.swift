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

        | Name | Details | State |
        | :- | :-: | -: |
        | Inkstone | Escaped \\| pipe and `code | pipe` | **Ready** |

        ```swift
        let value = "<tag>"
        ```
        """
        let result = MarkdownRenderer.render(source)
        precondition(result.headings.map(\.title) == ["Hello World"])
        precondition(result.html.contains("<h1 id=\"hello-world\" data-source-location=\"0\">"))
        precondition(result.html.contains("class=\"scroll-anchor-end\" data-source-location="))
        precondition(result.html.contains("type=\"checkbox\" disabled checked"))
        precondition(result.html.contains("<table>"))
        precondition(result.html.contains("text-align:center"))
        precondition(result.html.contains("text-align:right"))
        precondition(result.html.contains("Escaped | pipe"))
        precondition(result.html.contains("<code>code | pipe</code>"))
        precondition(result.html.contains("<strong>Ready</strong>"))
        precondition(result.html.contains("&lt;tag&gt;"))
        precondition(MarkdownRenderer.exportDocument(title: "Note", body: result.html).contains("<!doctype html>"))

        let extensions = MarkdownRenderer.render("""
        ---
        title: Inkstone
        ---

        Setext heading
        ==============

        ==highlighted== [unsafe](javascript:alert(1))

        $$
        x < y
        $$
        """)
        precondition(extensions.html.contains("class=\"frontmatter\""))
        precondition(extensions.html.contains("<h1 id=\"setext-heading\""))
        precondition(extensions.html.contains("<mark>highlighted</mark>"))
        precondition(!extensions.html.contains("javascript:"))
        precondition(extensions.html.contains("<div class=\"math-block\""))
        precondition(extensions.html.contains("x &lt; y"))

        let crlfSource = "intro\r\n\r\n## 中文标题\r\n"
        let heading = MarkdownRenderer.outline(crlfSource).first!
        let expectedHeadingLocation = (crlfSource as NSString).range(of: "##").location
        precondition(heading.sourceRange.location == expectedHeadingLocation)
        precondition(heading.title == "中文标题")
        print("Renderer smoke test passed")
    }
}
