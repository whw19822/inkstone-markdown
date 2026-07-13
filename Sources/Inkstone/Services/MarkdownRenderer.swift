import Foundation

struct RenderedMarkdown {
    let html: String
    let headings: [MarkdownHeading]
}

enum MarkdownRenderer {
    static func outline(_ markdown: String) -> [MarkdownHeading] {
        let lines = markdown.components(separatedBy: .newlines)
        var headings: [MarkdownHeading] = []
        var slugCounts: [String: Int] = [:]
        var sourceLocation = 0

        for line in lines {
            if let heading = parseHeading(line) {
                let baseSlug = slugify(heading.title)
                let count = slugCounts[baseSlug, default: 0]
                slugCounts[baseSlug] = count + 1
                let slug = count == 0 ? baseSlug : "\(baseSlug)-\(count + 1)"
                headings.append(MarkdownHeading(
                    id: slug,
                    level: heading.level,
                    title: heading.title,
                    sourceRange: NSRange(location: sourceLocation, length: (line as NSString).length)
                ))
            }
            sourceLocation += (line as NSString).length + 1
        }
        return headings
    }

    static func render(_ markdown: String) -> RenderedMarkdown {
        let lines = markdown.components(separatedBy: .newlines)
        var html: [String] = []
        var headings: [MarkdownHeading] = []
        var paragraph: [(text: String, sourceLocation: Int)] = []
        var listType: String?
        var inCodeBlock = false
        var codeLanguage = ""
        var codeLines: [String] = []
        var codeSourceLocation = 0
        var inMathBlock = false
        var mathLines: [String] = []
        var mathSourceLocation = 0
        var sourceLocation = 0
        var index = 0
        var slugCounts: [String: Int] = [:]

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let sourceLocation = paragraph[0].sourceLocation
            let text = paragraph.map(\.text).joined(separator: "\n")
            html.append("<p data-source-location=\"\(sourceLocation)\">\(inline(text).replacingOccurrences(of: "\n", with: "<br>"))</p>")
            paragraph.removeAll()
        }

        func closeList() {
            guard let type = listType else { return }
            html.append("</\(type)>")
            listType = nil
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            defer {
                sourceLocation += (line as NSString).length + 1
                index += 1
            }

            if inCodeBlock {
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                    let languageClass = codeLanguage.isEmpty ? "" : " class=\"language-\(escapeAttribute(codeLanguage))\""
                    html.append("<pre data-source-location=\"\(codeSourceLocation)\"><div class=\"code-label\">\(escapeHTML(codeLanguage))</div><code\(languageClass)>\(escapeHTML(codeLines.joined(separator: "\n")))</code></pre>")
                    codeLines.removeAll()
                    codeLanguage = ""
                    inCodeBlock = false
                } else {
                    codeLines.append(line)
                }
                continue
            }

            if inMathBlock {
                if trimmed == "$$" {
                    html.append("<div class=\"math-block\" data-source-location=\"\(mathSourceLocation)\">\(escapeHTML(mathLines.joined(separator: "\n")))</div>")
                    mathLines.removeAll()
                    inMathBlock = false
                } else {
                    mathLines.append(line)
                }
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                closeList()
                inCodeBlock = true
                codeSourceLocation = sourceLocation
                codeLanguage = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }

            if trimmed == "$$" {
                flushParagraph()
                closeList()
                inMathBlock = true
                mathSourceLocation = sourceLocation
                continue
            }

            if index == 0, trimmed == "---", let end = lines.dropFirst().firstIndex(of: "---") {
                var metadata: [String] = []
                if end > 1 {
                    for metadataIndex in 1..<end {
                        metadata.append("<div>\(inline(lines[metadataIndex]))</div>")
                    }
                }
                html.append("<details class=\"frontmatter\" data-source-location=\"\(sourceLocation)\"><summary>Document metadata</summary>\(metadata.joined())</details>")
                for skipped in 1...end {
                    sourceLocation += (lines[skipped] as NSString).length + 1
                }
                index = end
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                closeList()
                continue
            }

            if let heading = parseHeading(line) {
                flushParagraph()
                closeList()
                let baseSlug = slugify(heading.title)
                let count = slugCounts[baseSlug, default: 0]
                slugCounts[baseSlug] = count + 1
                let slug = count == 0 ? baseSlug : "\(baseSlug)-\(count + 1)"
                let range = NSRange(location: sourceLocation, length: (line as NSString).length)
                headings.append(MarkdownHeading(id: slug, level: heading.level, title: heading.title, sourceRange: range))
                html.append("<h\(heading.level) id=\"\(escapeAttribute(slug))\" data-source-location=\"\(sourceLocation)\">\(inline(heading.title))<a class=\"anchor\" href=\"#\(escapeAttribute(slug))\">#</a></h\(heading.level)>")
                continue
            }

            if isHorizontalRule(trimmed) {
                flushParagraph()
                closeList()
                html.append("<hr data-source-location=\"\(sourceLocation)\">")
                continue
            }

            if isTableHeader(at: index, lines: lines) {
                flushParagraph()
                closeList()
                let headers = tableCells(line)
                let alignments = tableAlignments(lines[index + 1])
                var rows: [[String]] = []
                var tableIndex = index + 2
                while tableIndex < lines.count, lines[tableIndex].contains("|"), !lines[tableIndex].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(tableCells(lines[tableIndex]))
                    tableIndex += 1
                }
                var table = "<div class=\"table-wrap\" data-source-location=\"\(sourceLocation)\"><table><thead><tr>"
                for (cellIndex, cell) in headers.enumerated() {
                    let alignment = alignments.indices.contains(cellIndex) ? alignments[cellIndex] : "left"
                    table += "<th style=\"text-align:\(alignment)\">\(inline(cell))</th>"
                }
                table += "</tr></thead><tbody>"
                for row in rows {
                    table += "<tr>"
                    for cellIndex in headers.indices {
                        let cell = row.indices.contains(cellIndex) ? row[cellIndex] : ""
                        let alignment = alignments.indices.contains(cellIndex) ? alignments[cellIndex] : "left"
                        table += "<td style=\"text-align:\(alignment)\">\(inline(cell))</td>"
                    }
                    table += "</tr>"
                }
                table += "</tbody></table></div>"
                html.append(table)
                for skipped in (index + 1)..<tableIndex {
                    sourceLocation += (lines[skipped] as NSString).length + 1
                }
                index = tableIndex - 1
                continue
            }

            if let quote = stripPrefix(line, pattern: #"^\s*>\s?(.*)$"#) {
                flushParagraph()
                closeList()
                html.append("<blockquote data-source-location=\"\(sourceLocation)\"><p>\(inline(quote))</p></blockquote>")
                continue
            }

            if let item = parseListItem(line) {
                flushParagraph()
                let desiredType = item.ordered ? "ol" : "ul"
                if listType != desiredType {
                    closeList()
                    html.append("<\(desiredType)>")
                    listType = desiredType
                }
                if let checked = item.checked {
                    html.append("<li class=\"task\" data-source-location=\"\(sourceLocation)\"><input type=\"checkbox\" disabled \(checked ? "checked" : "")><span>\(inline(item.text))</span></li>")
                } else {
                    html.append("<li data-source-location=\"\(sourceLocation)\">\(inline(item.text))</li>")
                }
                continue
            }

            paragraph.append((trimmed, sourceLocation))
        }

        if inCodeBlock {
            html.append("<pre data-source-location=\"\(codeSourceLocation)\"><code>\(escapeHTML(codeLines.joined(separator: "\n")))</code></pre>")
        }
        if inMathBlock {
            html.append("<div class=\"math-block\" data-source-location=\"\(mathSourceLocation)\">\(escapeHTML(mathLines.joined(separator: "\n")))</div>")
        }
        flushParagraph()
        closeList()
        html.append("<span class=\"scroll-anchor-end\" data-source-location=\"\((markdown as NSString).length)\"></span>")
        return RenderedMarkdown(html: html.joined(separator: "\n"), headings: headings)
    }

    static func exportDocument(title: String, body: String) -> String {
        """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(escapeHTML(title))</title><style>\(previewCSS)</style></head>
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
    li.task { list-style:none; margin-left:-1.3em; display:flex; gap:.6em; align-items:baseline; } li.task input { accent-color:var(--accent); }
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

    private static func parseHeading(_ line: String) -> (level: Int, title: String)? {
        guard let match = firstMatch(#"^\s*(#{1,6})\s+(.+?)\s*#*\s*$"#, in: line), match.numberOfRanges == 3 else { return nil }
        let ns = line as NSString
        return (ns.substring(with: match.range(at: 1)).count, ns.substring(with: match.range(at: 2)))
    }

    private static func parseListItem(_ line: String) -> (ordered: Bool, checked: Bool?, text: String)? {
        if let match = firstMatch(#"^\s*[-+*]\s+(?:\[([ xX])\]\s+)?(.+)$"#, in: line) {
            let ns = line as NSString
            let checkRange = match.range(at: 1)
            let checked: Bool? = checkRange.location == NSNotFound ? nil : ns.substring(with: checkRange).lowercased() == "x"
            return (false, checked, ns.substring(with: match.range(at: 2)))
        }
        if let match = firstMatch(#"^\s*\d+[.)]\s+(.+)$"#, in: line) {
            return (true, nil, (line as NSString).substring(with: match.range(at: 1)))
        }
        return nil
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        firstMatch(#"^\s*((\*\s*){3,}|(-\s*){3,}|(_\s*){3,})$"#, in: line) != nil
    }

    private static func isTableHeader(at index: Int, lines: [String]) -> Bool {
        guard index + 1 < lines.count, lines[index].contains("|") else { return false }
        return firstMatch(#"^\s*\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)+\|?\s*$"#, in: lines[index + 1]) != nil
    }

    private static func tableCells(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        return value.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func tableAlignments(_ line: String) -> [String] {
        tableCells(line).map { cell in
            let value = cell.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix(":"), value.hasSuffix(":") { return "center" }
            if value.hasSuffix(":") { return "right" }
            return "left"
        }
    }

    private static func inline(_ text: String) -> String {
        let pattern = #"`([^`]+)`"#
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = text as NSString
        var output = ""
        var location = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let preceding = ns.substring(with: NSRange(location: location, length: match.range.location - location))
            output += inlineMarkup(escapeHTML(preceding))
            output += "<code>\(escapeHTML(ns.substring(with: match.range(at: 1))))</code>"
            location = NSMaxRange(match.range)
        }
        if location < ns.length {
            output += inlineMarkup(escapeHTML(ns.substring(from: location)))
        }
        return output
    }

    private static func inlineMarkup(_ escaped: String) -> String {
        var value = escaped
        value = replace(#"!\[([^\]]*)\]\(([^\s\)]+)(?:\s+&quot;([^&]*)&quot;)?\)"#, in: value, with: #"<img src="$2" alt="$1" title="$3">"#)
        value = replace(#"\[([^\]]+)\]\(([^\s\)]+)(?:\s+&quot;([^&]*)&quot;)?\)"#, in: value, with: #"<a href="$2" title="$3">$1</a>"#)
        value = replace(#"&lt;(https?://[^&]+)&gt;"#, in: value, with: #"<a href="$1">$1</a>"#)
        value = replace(#"\*\*(.+?)\*\*|__(.+?)__"#, in: value, with: #"<strong>$1$2</strong>"#)
        value = replace(#"~~(.+?)~~"#, in: value, with: #"<del>$1</del>"#)
        value = replace(#"==(.+?)=="#, in: value, with: #"<mark>$1</mark>"#)
        value = replace(#"(?<!\*)\*([^*]+)\*(?!\*)|(?<!_)_([^_]+)_(?!_)"#, in: value, with: #"<em>$1$2</em>"#)
        return value
    }

    private static func stripPrefix(_ line: String, pattern: String) -> String? {
        guard let match = firstMatch(pattern, in: line) else { return nil }
        return (line as NSString).substring(with: match.range(at: 1))
    }

    private static func slugify(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let slug = folded.replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "section" : slug
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func escapeAttribute(_ text: String) -> String {
        escapeHTML(text).replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func firstMatch(_ pattern: String, in string: String) -> NSTextCheckingResult? {
        let regex = try? NSRegularExpression(pattern: pattern)
        return regex?.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length))
    }

    private static func replace(_ pattern: String, in string: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return string }
        return regex.stringByReplacingMatches(in: string, range: NSRange(location: 0, length: (string as NSString).length), withTemplate: template)
    }
}
