import Foundation
import Markdown

struct RenderedMarkdown {
    let html: String
    let headings: [MarkdownHeading]
}

/// Converts CommonMark and GFM into the HTML shell used by Inkstone's WebKit preview.
///
/// Inkstone-specific presentation features such as Front Matter, highlight spans, math
/// blocks, and source-location attributes are layered on top of the standard Markdown AST.
enum MarkdownRenderer {
    static func outline(_ markdown: String) -> [MarkdownHeading] {
        let prepared = MarkdownPreprocessor.prepare(markdown)
        let sourceIndex = SourceLocationIndex(markdown)
        let document = Document(parsing: prepared.markdown, options: [.disableSmartOpts])
        var collector = MarkdownHeadingCollector(sourceIndex: sourceIndex)
        collector.visit(document)
        return collector.headings
    }

    static func render(_ markdown: String) -> RenderedMarkdown {
        let prepared = MarkdownPreprocessor.prepare(markdown)
        let sourceIndex = SourceLocationIndex(markdown)
        let document = Document(parsing: prepared.markdown, options: [.disableSmartOpts])
        var renderer = MarkdownHTMLRenderer(
            sourceIndex: sourceIndex,
            mathBlockStartLines: prepared.mathBlockStartLines
        )

        var html: [String] = []
        if let frontMatterHTML = prepared.frontMatterHTML {
            html.append(frontMatterHTML)
        }

        let body = renderer.visit(document).trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            html.append(body)
        }

        html.append("<span class=\"scroll-anchor-end\" data-source-location=\"\((markdown as NSString).length)\"></span>")
        return RenderedMarkdown(html: html.joined(separator: "\n"), headings: renderer.headings)
    }

    static func exportDocument(title: String, body: String) -> String {
        """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(HTML.escape(title))</title><style>\(previewCSS)</style></head>
        <body><main id="content">\(body)</main></body></html>
        """
    }

    static let previewCSS = """
    :root { color-scheme: light dark; --bg:#fbfbfa; --text:#282826; --muted:#797974; --line:#e7e6e2; --soft:#f3f2ef; --accent:#b65f3a; --code:#f3f1ed; --quote:#f7f2ec; }
    @media (prefers-color-scheme: dark) { :root { --bg:#1d1d1c; --text:#e9e8e4; --muted:#9a9993; --line:#393936; --soft:#272725; --accent:#e08a61; --code:#272725; --quote:#282522; } }
    :root[data-theme="light"] { color-scheme:light; --bg:#fbfbfa; --text:#282826; --muted:#797974; --line:#e7e6e2; --soft:#f3f2ef; --accent:#b65f3a; --code:#f3f1ed; --quote:#f7f2ec; }
    :root[data-theme="dark"] { color-scheme:dark; --bg:#1d1d1c; --text:#e9e8e4; --muted:#9a9993; --line:#393936; --soft:#272725; --accent:#e08a61; --code:#272725; --quote:#282522; }
    * { box-sizing:border-box; }
    html { scroll-behavior:smooth; }
    body { margin:0; background:var(--bg); color:var(--text); font:16px/1.72 ui-sans-serif,-apple-system,BlinkMacSystemFont,"SF Pro Text","Helvetica Neue",sans-serif; -webkit-font-smoothing:antialiased; }
    main { width:min(100% - 72px, 800px); min-height:100vh; margin:0 auto; padding:64px 0 140px; }
    h1,h2,h3,h4,h5,h6 { position:relative; color:var(--text); line-height:1.22; letter-spacing:-.025em; margin:2.15em 0 .75em; font-weight:700; }
    h1 { font-size:2.38em; margin-top:.2em; padding-bottom:.35em; border-bottom:1px solid var(--line); }
    h2 { font-size:1.7em; padding-bottom:.25em; border-bottom:1px solid var(--line); }
    h3 { font-size:1.32em; } h4 { font-size:1.1em; }
    .anchor { opacity:0; position:absolute; left:-1em; color:var(--muted); text-decoration:none; font-weight:400; }
    h1:hover .anchor,h2:hover .anchor,h3:hover .anchor { opacity:.6; }
    p { margin:0 0 1.15em; }
    a { color:var(--accent); text-decoration-thickness:1px; text-underline-offset:3px; }
    strong { font-weight:680; } mark { background:#f2d58a80; color:inherit; padding:.05em .18em; border-radius:3px; }
    blockquote { margin:1.4em 0; padding:.85em 1.15em; border-left:3px solid var(--accent); background:var(--quote); color:var(--muted); border-radius:0 8px 8px 0; }
    blockquote p:last-child { margin:0; }
    ul,ol { padding-left:1.55em; margin:0 0 1.15em; } li { padding-left:.25em; margin:.25em 0; } li::marker { color:var(--muted); }
    li.task { list-style:none; margin-left:-1.3em; display:flex; gap:.6em; align-items:baseline; } li.task input { accent-color:var(--accent); } li.task > span,li.task > div { min-width:0; flex:1; } li.task > div > p:first-child { margin-top:0; } li.task > div > p:last-child { margin-bottom:0; }
    code { font: .88em/1.55 ui-monospace,"SFMono-Regular",Menlo,monospace; background:var(--code); padding:.18em .38em; border:1px solid var(--line); border-radius:5px; }
    pre { position:relative; overflow:auto; margin:1.5em 0; padding:1.15em 1.25em; background:var(--code); border:1px solid var(--line); border-radius:10px; }
    pre code { padding:0; border:0; background:none; white-space:pre; } .code-label { float:right; color:var(--muted); font:11px/1 ui-monospace,monospace; text-transform:uppercase; }
    .table-wrap { overflow:auto; margin:1.4em 0; border:1px solid var(--line); border-radius:9px; } table { width:100%; border-collapse:collapse; font-size:.94em; }
    th,td { padding:.65em .85em; border-right:1px solid var(--line); border-bottom:1px solid var(--line); } th:last-child,td:last-child { border-right:0; } tr:last-child td { border-bottom:0; } th { background:var(--soft); font-weight:650; }
    hr { border:0; border-top:1px solid var(--line); margin:2.4em 0; }
    img { display:block; max-width:100%; height:auto; margin:1.6em auto; border-radius:8px; }
    .frontmatter { margin:0 0 2em; padding:.8em 1em; color:var(--muted); background:var(--soft); border:1px solid var(--line); border-radius:8px; font:13px/1.55 ui-monospace,monospace; }
    .frontmatter summary { cursor:pointer; font-family:ui-sans-serif,-apple-system,sans-serif; font-weight:600; }
    .math-block { overflow:auto; margin:1.5em 0; padding:1em; text-align:center; background:var(--soft); border-radius:8px; font:italic 1em/1.7 Georgia,serif; white-space:pre-wrap; }
    .scroll-anchor-end { display:block; height:1px; }
    @media print { :root { --bg:#fff; --text:#111; --line:#ddd; --soft:#f7f7f7; --code:#f7f7f7; } main { width:auto; padding:0; } }
    """
}

private struct PreparedMarkdown {
    let markdown: String
    let frontMatterHTML: String?
    let mathBlockStartLines: Set<Int>
}

private enum MarkdownPreprocessor {
    static func prepare(_ source: String) -> PreparedMarkdown {
        var lines = splitLines(source)
        var firstContentLine = 0
        var frontMatterHTML: String?

        if let firstLine = lines.first,
           firstLine.trimmingCharacters(in: .whitespaces) == "---",
           let endIndex = lines.indices.dropFirst().first(where: {
               lines[$0].trimmingCharacters(in: .whitespaces) == "---"
           }) {
            let metadata = lines[(lines.startIndex + 1)..<endIndex]
            frontMatterHTML = "<details class=\"frontmatter\" data-source-location=\"0\"><summary>Document metadata</summary>\(metadata.map { "<div>\(HTML.escape($0))</div>" }.joined())</details>"
            for index in lines.startIndex...endIndex {
                lines[index] = ""
            }
            firstContentLine = endIndex + 1
        }

        var mathBlockStartLines = Set<Int>()
        var activeCodeFence: (character: Character, length: Int)?
        var index = firstContentLine

        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)

            if let fence = activeCodeFence {
                if closesFence(trimmed, fence) {
                    activeCodeFence = nil
                }
                index += 1
                continue
            }

            if let fence = openingFence(trimmed) {
                activeCodeFence = fence
                index += 1
                continue
            }

            guard trimmed == "$$" else {
                index += 1
                continue
            }

            let startIndex = index
            var endIndex = index + 1
            while endIndex < lines.count,
                  lines[endIndex].trimmingCharacters(in: .whitespaces) != "$$" {
                endIndex += 1
            }

            let content = Array(lines[(startIndex + 1)..<min(endIndex, lines.count)])
            let fence = mathFence(for: content)
            lines[startIndex] = fence
            mathBlockStartLines.insert(startIndex + 1)

            if endIndex < lines.count {
                lines[endIndex] = fence
                index = endIndex + 1
            } else {
                lines.append(fence)
                index = lines.count
            }
        }

        normalizeTableCodeSpans(in: &lines, startingAt: firstContentLine)

        return PreparedMarkdown(
            markdown: lines.joined(separator: "\n"),
            frontMatterHTML: frontMatterHTML,
            mathBlockStartLines: mathBlockStartLines
        )
    }

    private static func openingFence(_ line: String) -> (character: Character, length: Int)? {
        guard let character = line.first, character == "`" || character == "~" else { return nil }
        let length = line.prefix { $0 == character }.count
        return length >= 3 ? (character, length) : nil
    }

    private static func splitLines(_ source: String) -> [String] {
        var lines: [String] = []
        var start = source.startIndex
        var index = source.startIndex

        while index < source.endIndex {
            let character = source[index]
            guard character == "\r" || character == "\n" else {
                index = source.index(after: index)
                continue
            }

            lines.append(String(source[start..<index]))
            let next = source.index(after: index)
            if character == "\r", next < source.endIndex, source[next] == "\n" {
                index = source.index(after: next)
            } else {
                index = next
            }
            start = index
        }

        lines.append(String(source[start...]))
        return lines
    }

    private static func closesFence(_ line: String, _ fence: (character: Character, length: Int)) -> Bool {
        guard let candidate = openingFence(line), candidate.character == fence.character else { return false }
        return candidate.length >= fence.length
    }

    private static func mathFence(for lines: [String]) -> String {
        let backticks = maximumRun(of: "`", in: lines)
        let tildes = maximumRun(of: "~", in: lines)
        let character: Character = backticks <= tildes ? "`" : "~"
        let length = max(3, min(backticks, tildes) + 1)
        return String(repeating: String(character), count: length)
    }

    private static func maximumRun(of character: Character, in lines: [String]) -> Int {
        lines.reduce(into: 0) { maximum, line in
            var run = 0
            for candidate in line {
                if candidate == character {
                    run += 1
                    maximum = max(maximum, run)
                } else {
                    run = 0
                }
            }
        }
    }

    /// cmark-gfm requires table pipes inside code spans to be escaped before it builds
    /// the table AST. Inkstone historically accepted them unescaped, so normalize only
    /// recognized table rows before handing the document to the standard parser.
    private static func normalizeTableCodeSpans(in lines: inout [String], startingAt startIndex: Int) {
        var activeCodeFence: (character: Character, length: Int)?
        var index = startIndex

        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)

            if let fence = activeCodeFence {
                if closesFence(trimmed, fence) {
                    activeCodeFence = nil
                }
                index += 1
                continue
            }

            if let fence = openingFence(trimmed) {
                activeCodeFence = fence
                index += 1
                continue
            }

            guard index + 1 < lines.count, isTableSeparator(lines[index + 1]) else {
                index += 1
                continue
            }

            lines[index] = escapingPipesInsideCodeSpans(lines[index])
            var rowIndex = index + 2
            while rowIndex < lines.count {
                let row = lines[rowIndex]
                guard !row.trimmingCharacters(in: .whitespaces).isEmpty, row.contains("|") else { break }
                lines[rowIndex] = escapingPipesInsideCodeSpans(row)
                rowIndex += 1
            }
            index = rowIndex
        }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        let cells = value.split(separator: "|", omittingEmptySubsequences: false)
        guard cells.count >= 2 else { return false }
        return cells.allSatisfy { cell in
            let value = cell.trimmingCharacters(in: .whitespaces)
            return value.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil
        }
    }

    private static func escapingPipesInsideCodeSpans(_ line: String) -> String {
        let characters = Array(line)
        var output = ""
        var index = 0
        var escaped = false
        var codeFenceLength: Int?

        while index < characters.count {
            let character = characters[index]

            if escaped {
                output.append(character)
                escaped = false
                index += 1
                continue
            }

            if character == "\\" {
                output.append(character)
                escaped = true
                index += 1
                continue
            }

            if character == "`" {
                var end = index
                while end < characters.count, characters[end] == "`" {
                    end += 1
                }
                let length = end - index
                output.append(contentsOf: String(characters[index..<end]))
                if codeFenceLength == length {
                    codeFenceLength = nil
                } else if codeFenceLength == nil {
                    codeFenceLength = length
                }
                index = end
                continue
            }

            if character == "|", codeFenceLength != nil {
                output.append("\\")
            }
            output.append(character)
            index += 1
        }

        return output
    }
}

private struct SourceLocationIndex {
    private struct Line {
        let utf16Start: Int
        let text: String
    }

    private let lines: [Line]

    init(_ source: String) {
        let string = source as NSString
        var lines: [Line] = []
        var start = 0
        var index = 0

        while index < string.length {
            let codeUnit = string.character(at: index)
            guard codeUnit == 0x0D || codeUnit == 0x0A else {
                index += 1
                continue
            }

            lines.append(Line(
                utf16Start: start,
                text: string.substring(with: NSRange(location: start, length: index - start))
            ))
            if codeUnit == 0x0D,
               index + 1 < string.length,
               string.character(at: index + 1) == 0x0A {
                index += 2
            } else {
                index += 1
            }
            start = index
        }

        lines.append(Line(
            utf16Start: start,
            text: string.substring(with: NSRange(location: start, length: string.length - start))
        ))
        self.lines = lines
    }

    func utf16Offset(for location: SourceLocation) -> Int? {
        guard lines.indices.contains(location.line - 1) else { return nil }

        let line = lines[location.line - 1]
        let byteOffset = max(0, location.column - 1)
        let bytes = line.text.utf8.prefix(byteOffset)
        guard bytes.count == byteOffset else { return nil }

        let lineOffset = (String(decoding: bytes, as: UTF8.self) as NSString).length
        return line.utf16Start + lineOffset
    }

    func utf16Range<M: Markup>(for markup: M) -> NSRange? {
        guard let range = markup.range,
              let start = utf16Offset(for: range.lowerBound),
              let end = utf16Offset(for: range.upperBound) else { return nil }
        return NSRange(location: start, length: max(0, end - start))
    }
}

private struct MarkdownHeadingCollector: MarkupVisitor {
    typealias Result = Void

    let sourceIndex: SourceLocationIndex
    private(set) var headings: [MarkdownHeading] = []
    private var slugCounts: [String: Int] = [:]

    mutating func defaultVisit(_ markup: Markup) {
        for child in markup.children {
            visit(child)
        }
    }

    mutating func visitHeading(_ heading: Heading) {
        let title = heading.plainText
        let id = nextSlug(for: title)
        let sourceRange = sourceIndex.utf16Range(for: heading)
            ?? NSRange(location: sourceIndex.utf16Offset(for: heading.range?.lowerBound ?? SourceLocation(line: 1, column: 1, source: nil)) ?? 0, length: 0)
        headings.append(MarkdownHeading(id: id, level: heading.level, title: title, sourceRange: sourceRange))
    }

    private mutating func nextSlug(for title: String) -> String {
        let base = HTML.slugify(title)
        let count = slugCounts[base, default: 0]
        slugCounts[base] = count + 1
        return count == 0 ? base : "\(base)-\(count + 1)"
    }
}

private struct MarkdownHTMLRenderer: MarkupVisitor {
    typealias Result = String

    let sourceIndex: SourceLocationIndex
    let mathBlockStartLines: Set<Int>
    private(set) var headings: [MarkdownHeading] = []
    private var slugCounts: [String: Int] = [:]
    private var tableAlignments: [Table.ColumnAlignment?] = []
    private var inTableHead = false
    private var currentTableColumn = 0

    mutating func defaultVisit(_ markup: Markup) -> String {
        renderChildren(of: markup)
    }

    mutating func visitDocument(_ document: Document) -> String {
        renderChildren(of: document, separator: "\n")
    }

    mutating func visitHeading(_ heading: Heading) -> String {
        let title = heading.plainText
        let id = nextSlug(for: title)
        let sourceRange = sourceIndex.utf16Range(for: heading)
            ?? NSRange(location: sourceOffset(for: heading) ?? 0, length: 0)
        headings.append(MarkdownHeading(id: id, level: heading.level, title: title, sourceRange: sourceRange))
        let content = renderChildren(of: heading)
        let escapedID = HTML.attribute(id)
        return "<h\(heading.level) id=\"\(escapedID)\"\(sourceAttribute(for: heading))>\(content)<a class=\"anchor\" href=\"#\(escapedID)\">#</a></h\(heading.level)>"
    }

    mutating func visitParagraph(_ paragraph: Paragraph) -> String {
        "<p\(sourceAttribute(for: paragraph))>\(renderChildren(of: paragraph))</p>"
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) -> String {
        "<blockquote\(sourceAttribute(for: blockQuote))>\(renderChildren(of: blockQuote, separator: "\n"))</blockquote>"
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) -> String {
        if let line = codeBlock.range?.lowerBound.line,
           mathBlockStartLines.contains(line) {
            return "<div class=\"math-block\"\(sourceAttribute(for: codeBlock))>\(HTML.escape(codeBlock.code))</div>"
        }

        let language = codeBlock.language?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let languageClass = language.isEmpty ? "" : " class=\"language-\(HTML.attribute(language))\""
        return "<pre\(sourceAttribute(for: codeBlock))><div class=\"code-label\">\(HTML.escape(language))</div><code\(languageClass)>\(HTML.escape(codeBlock.code))</code></pre>"
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) -> String {
        "<hr\(sourceAttribute(for: thematicBreak))>"
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) -> String {
        "<p\(sourceAttribute(for: html))>\(HTML.escape(html.rawHTML))</p>"
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) -> String {
        "<ul\(sourceAttribute(for: unorderedList))>\(renderChildren(of: unorderedList, separator: "\n"))</ul>"
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) -> String {
        let start = orderedList.startIndex == 1 ? "" : " start=\"\(orderedList.startIndex)\""
        return "<ol\(start)\(sourceAttribute(for: orderedList))>\(renderChildren(of: orderedList, separator: "\n"))</ol>"
    }

    mutating func visitListItem(_ listItem: ListItem) -> String {
        let content: String
        if listItem.childCount == 1, let paragraph = listItem.child(at: 0) as? Paragraph {
            content = renderChildren(of: paragraph)
        } else {
            content = renderChildren(of: listItem, separator: "\n")
        }

        guard let checkbox = listItem.checkbox else {
            return "<li\(sourceAttribute(for: listItem))>\(content)</li>"
        }

        let checked: String
        switch checkbox {
        case .checked: checked = " checked"
        case .unchecked: checked = ""
        }

        let wrapper = listItem.childCount == 1 ? "span" : "div"
        return "<li class=\"task\"\(sourceAttribute(for: listItem))><input type=\"checkbox\" disabled\(checked)><\(wrapper)>\(content)</\(wrapper)></li>"
    }

    mutating func visitTable(_ table: Table) -> String {
        let previousAlignments = tableAlignments
        let previousHeadState = inTableHead
        let previousColumn = currentTableColumn
        defer {
            tableAlignments = previousAlignments
            inTableHead = previousHeadState
            currentTableColumn = previousColumn
        }

        tableAlignments = table.columnAlignments
        return "<div class=\"table-wrap\"\(sourceAttribute(for: table))><table>\(renderChildren(of: table, separator: "\n"))</table></div>"
    }

    mutating func visitTableHead(_ tableHead: Table.Head) -> String {
        let previousHeadState = inTableHead
        let previousColumn = currentTableColumn
        defer {
            inTableHead = previousHeadState
            currentTableColumn = previousColumn
        }

        inTableHead = true
        currentTableColumn = 0
        return "<thead><tr>\(renderChildren(of: tableHead))</tr></thead>"
    }

    mutating func visitTableBody(_ tableBody: Table.Body) -> String {
        guard !tableBody.isEmpty else { return "" }
        return "<tbody>\(renderChildren(of: tableBody, separator: "\n"))</tbody>"
    }

    mutating func visitTableRow(_ tableRow: Table.Row) -> String {
        let previousColumn = currentTableColumn
        defer { currentTableColumn = previousColumn }
        currentTableColumn = 0
        return "<tr>\(renderChildren(of: tableRow))</tr>"
    }

    mutating func visitTableCell(_ tableCell: Table.Cell) -> String {
        guard tableCell.colspan > 0, tableCell.rowspan > 0 else { return "" }
        let column = currentTableColumn
        currentTableColumn += Int(tableCell.colspan)
        let element = inTableHead ? "th" : "td"
        let alignment: String
        if tableAlignments.indices.contains(column), let value = tableAlignments[column] {
            switch value {
            case .left: alignment = " style=\"text-align:left\""
            case .center: alignment = " style=\"text-align:center\""
            case .right: alignment = " style=\"text-align:right\""
            }
        } else {
            alignment = ""
        }
        let rowspan = tableCell.rowspan > 1 ? " rowspan=\"\(tableCell.rowspan)\"" : ""
        let colspan = tableCell.colspan > 1 ? " colspan=\"\(tableCell.colspan)\"" : ""
        return "<\(element)\(alignment)\(rowspan)\(colspan)>\(renderChildren(of: tableCell))</\(element)>"
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) -> String {
        "<code>\(HTML.escape(inlineCode.code))</code>"
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) -> String {
        "<em>\(renderChildren(of: emphasis))</em>"
    }

    mutating func visitStrong(_ strong: Strong) -> String {
        "<strong>\(renderChildren(of: strong))</strong>"
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) -> String {
        "<del>\(renderChildren(of: strikethrough))</del>"
    }

    mutating func visitLink(_ link: Link) -> String {
        let content = renderChildren(of: link)
        guard let destination = link.destination,
              let safeDestination = HTML.safeURL(destination, isImage: false) else { return content }
        let title = link.title.map { " title=\"\(HTML.attribute($0))\"" } ?? ""
        return "<a href=\"\(HTML.attribute(safeDestination))\"\(title)>\(content)</a>"
    }

    mutating func visitImage(_ image: Image) -> String {
        let alt = HTML.attribute(image.plainText)
        guard let source = image.source,
              let safeSource = HTML.safeURL(source, isImage: true) else { return alt }
        let title = image.title.map { " title=\"\(HTML.attribute($0))\"" } ?? ""
        return "<img src=\"\(HTML.attribute(safeSource))\" alt=\"\(alt)\"\(title)>"
    }

    mutating func visitText(_ text: Text) -> String {
        HTML.highlightedText(text.string)
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) -> String {
        "\n"
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) -> String {
        "<br>"
    }

    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) -> String {
        HTML.escape(inlineHTML.rawHTML)
    }

    mutating func visitSymbolLink(_ symbolLink: SymbolLink) -> String {
        symbolLink.destination.map { "<code>\(HTML.escape($0))</code>" } ?? ""
    }

    private mutating func renderChildren<M: Markup>(of markup: M, separator: String = "") -> String {
        var rendered: [String] = []
        for child in markup.children {
            rendered.append(visit(child))
        }
        return rendered.joined(separator: separator)
    }

    private func sourceOffset<M: Markup>(for markup: M) -> Int? {
        markup.range.flatMap { sourceIndex.utf16Offset(for: $0.lowerBound) }
    }

    private func sourceAttribute<M: Markup>(for markup: M) -> String {
        sourceOffset(for: markup).map { " data-source-location=\"\($0)\"" } ?? ""
    }

    private mutating func nextSlug(for title: String) -> String {
        let base = HTML.slugify(title)
        let count = slugCounts[base, default: 0]
        slugCounts[base] = count + 1
        return count == 0 ? base : "\(base)-\(count + 1)"
    }
}

private enum HTML {
    private static let highlightExpression = try! NSRegularExpression(pattern: #"==(.+?)=="#)

    static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func attribute(_ value: String) -> String {
        escape(value).replacingOccurrences(of: "'", with: "&#39;")
    }

    static func highlightedText(_ value: String) -> String {
        let escaped = escape(value)
        let range = NSRange(location: 0, length: (escaped as NSString).length)
        return highlightExpression.stringByReplacingMatches(
            in: escaped,
            range: range,
            withTemplate: "<mark>$1</mark>"
        )
    }

    static func slugify(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let slug = folded.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "section" : slug
    }

    static func safeURL(_ value: String, isImage: Bool) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let colon = trimmed.firstIndex(of: ":") else { return trimmed }

        let candidate = String(trimmed[..<colon])
        let validScheme = candidate.first?.isLetter == true
            && candidate.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }
        guard validScheme else { return trimmed }

        switch candidate.lowercased() {
        case "http", "https", "mailto", "file":
            return trimmed
        case "data" where isImage:
            return trimmed
        default:
            return nil
        }
    }
}
