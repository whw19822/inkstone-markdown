import Foundation

struct MarkdownHeading: Identifiable, Equatable {
    let id: String
    let level: Int
    let title: String
    let sourceRange: NSRange
}

@main
enum PresentationRegression {
    static func main() {
        let source = """
        # 中文标题 😀

        这里有 **粗体**、*斜体*、==高亮== 和 [链接](https://example.com)。

        - [x] 已完成
        - [ ] 待处理

        ![示例](assets/example.png)

        | 名称 | 状态 |
        | --- | --- |
        | Inkstone | Ready |
        """
        let snapshot = MarkdownPresentationParser.parse(source)
        let nsSource = source as NSString

        precondition(snapshot.source == source)
        precondition(snapshot.headings.map(\.title) == ["中文标题 😀"])
        precondition(nsSource.substring(with: snapshot.headings[0].sourceRange) == "# 中文标题 😀")
        precondition(snapshot.tasks.count == 2)
        precondition(nsSource.substring(with: snapshot.tasks[0].stateRange) == "x")
        precondition(nsSource.substring(with: snapshot.tasks[1].stateRange) == " ")
        precondition(snapshot.images.first?.source == "assets/example.png")
        precondition(snapshot.tables.first?.rows.count == 2)
        precondition(snapshot.spans.contains { $0.kind == .highlight })

        let listMarkers = snapshot.spans
            .filter { $0.kind == .listItem }
            .flatMap(\.markerRanges)
            .map { nsSource.substring(with: $0) }
        precondition(listMarkers == ["- ", "- "])

        for span in snapshot.spans {
            precondition(span.range.location != NSNotFound)
            precondition(NSMaxRange(span.range) <= nsSource.length)
            for markerRange in span.markerRanges {
                precondition(NSMaxRange(markerRange) <= nsSource.length)
            }
        }

        let mathBlocks = MarkdownPresentationParser.parse("""
        $$
        rendered math
        $$

        ```markdown
        $$
        literal code
        $$
        ```
        """).spans.filter { $0.kind == .mathBlock }
        precondition(mathBlocks.count == 1, "Math delimiters inside code fences were misclassified")

        let codeTask = MarkdownPresentationParser.parse("""
        ```markdown
        - [x] literal code
        ```
        """)
        precondition(codeTask.tasks.isEmpty, "Task syntax inside a code fence became interactive")
        print("Presentation regression passed")
    }
}
