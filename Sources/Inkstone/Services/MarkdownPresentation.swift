import Foundation
import Markdown

struct MarkdownPresentationSnapshot: Equatable {
    let source: String
    let spans: [MarkdownPresentationSpan]
    let headings: [MarkdownHeading]
    let tasks: [MarkdownTaskItem]
    let images: [MarkdownImageItem]
    let tables: [MarkdownTableItem]
}

struct MarkdownPresentationSpan: Equatable {
    enum Kind: Equatable {
        case heading(Int)
        case strong
        case emphasis
        case strikethrough
        case highlight
        case inlineCode
        case codeBlock
        case blockQuote
        case link(String?)
        case listItem
        case thematicBreak
        case table
        case mathBlock
        case frontMatter
    }

    let kind: Kind
    let range: NSRange
    let markerRanges: [NSRange]
}

struct MarkdownTaskItem: Equatable {
    let itemRange: NSRange
    let markerRange: NSRange
    let stateRange: NSRange
    let isChecked: Bool
}

struct MarkdownImageItem: Equatable {
    let range: NSRange
    let source: String
    let altText: String
}

struct MarkdownTableItem: Equatable {
    let range: NSRange
    let rows: [[String]]
}

enum MarkdownPresentationParser {
    static func parse(_ source: String) -> MarkdownPresentationSnapshot {
        let mapper = SourceRangeMapper(source: source)
        let document = Document(parsing: source)
        var spans: [MarkdownPresentationSpan] = []
        var headings: [MarkdownHeading] = []
        var images: [MarkdownImageItem] = []
        var tables: [MarkdownTableItem] = []
        var slugCounts: [String: Int] = [:]

        func markerGaps(for node: Markup, in range: NSRange) -> [NSRange] {
            let childRanges = node.children.compactMap { child -> NSRange? in
                guard let childRange = mapper.nsRange(child.range),
                      childRange.location >= range.location,
                      NSMaxRange(childRange) <= NSMaxRange(range) else { return nil }
                return childRange
            }.sorted { $0.location < $1.location }
            guard let first = childRanges.first, let last = childRanges.last else { return [] }
            var gaps: [NSRange] = []
            if first.location > range.location {
                gaps.append(NSRange(location: range.location, length: first.location - range.location))
            }
            if NSMaxRange(last) < NSMaxRange(range) {
                gaps.append(NSRange(location: NSMaxRange(last), length: NSMaxRange(range) - NSMaxRange(last)))
            }
            return gaps.filter { $0.length > 0 }
        }

        func walk(_ node: Markup) {
            guard let range = mapper.nsRange(node.range) else {
                for child in node.children { walk(child) }
                return
            }

            switch node {
            case let heading as Heading:
                let title = heading.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                let baseSlug = slugify(title)
                let count = slugCounts[baseSlug, default: 0]
                slugCounts[baseSlug] = count + 1
                let slug = count == 0 ? baseSlug : "\(baseSlug)-\(count + 1)"
                headings.append(MarkdownHeading(
                    id: slug,
                    level: heading.level,
                    title: title,
                    sourceRange: range
                ))
                spans.append(MarkdownPresentationSpan(
                    kind: .heading(heading.level),
                    range: range,
                    markerRanges: markerGaps(for: node, in: range)
                ))

            case is Strong:
                spans.append(MarkdownPresentationSpan(
                    kind: .strong,
                    range: range,
                    markerRanges: markerGaps(for: node, in: range)
                ))

            case is Emphasis:
                spans.append(MarkdownPresentationSpan(
                    kind: .emphasis,
                    range: range,
                    markerRanges: markerGaps(for: node, in: range)
                ))

            case is Strikethrough:
                spans.append(MarkdownPresentationSpan(
                    kind: .strikethrough,
                    range: range,
                    markerRanges: markerGaps(for: node, in: range)
                ))

            case is InlineCode:
                spans.append(MarkdownPresentationSpan(
                    kind: .inlineCode,
                    range: range,
                    markerRanges: inlineCodeMarkers(in: range, source: source)
                ))

            case let link as Link:
                spans.append(MarkdownPresentationSpan(
                    kind: .link(link.destination),
                    range: range,
                    markerRanges: markerGaps(for: node, in: range)
                ))

            case let image as Image:
                if let imageSource = image.source, !imageSource.isEmpty {
                    images.append(MarkdownImageItem(
                        range: range,
                        source: imageSource,
                        altText: image.plainText
                    ))
                }

            case is CodeBlock:
                spans.append(MarkdownPresentationSpan(
                    kind: .codeBlock,
                    range: range,
                    markerRanges: fencedBlockMarkers(in: range, source: source)
                ))

            case is BlockQuote:
                spans.append(MarkdownPresentationSpan(
                    kind: .blockQuote,
                    range: range,
                    markerRanges: linePrefixRanges(in: range, source: source, pattern: #"^\s*>\s?"#)
                ))

            case is ListItem:
                spans.append(MarkdownPresentationSpan(
                    kind: .listItem,
                    range: range,
                    markerRanges: firstLinePrefixRange(
                        in: range,
                        source: source,
                        pattern: #"^\s*(?:[-+*]|\d+[.)])\s+"#
                    )
                ))

            case is ThematicBreak:
                spans.append(MarkdownPresentationSpan(
                    kind: .thematicBreak,
                    range: range,
                    markerRanges: [range]
                ))

            case is Table:
                spans.append(MarkdownPresentationSpan(kind: .table, range: range, markerRanges: []))
                if let table = parseTable(in: range, source: source) {
                    tables.append(table)
                }

            default:
                break
            }

            for child in node.children { walk(child) }
        }

        walk(document)
        let codeBlockRanges = spans.compactMap { span -> NSRange? in
            if case .codeBlock = span.kind { return span.range }
            return nil
        }
        let tasks = taskItems(in: source, excluding: codeBlockRanges)
        spans.append(contentsOf: customBlockSpans(in: source, excluding: codeBlockRanges))
        let codeRanges = spans.compactMap { span -> NSRange? in
            switch span.kind {
            case .inlineCode, .codeBlock: span.range
            default: nil
            }
        }
        spans.append(contentsOf: highlightSpans(in: source, excluding: codeRanges))

        return MarkdownPresentationSnapshot(
            source: source,
            spans: spans,
            headings: headings,
            tasks: tasks,
            images: images,
            tables: tables
        )
    }

    private static func inlineCodeMarkers(in range: NSRange, source: String) -> [NSRange] {
        let value = (source as NSString).substring(with: range)
        let openingCount = value.prefix { $0 == "`" }.count
        guard openingCount > 0, (value as NSString).length >= openingCount * 2 else { return [] }
        return [
            NSRange(location: range.location, length: openingCount),
            NSRange(location: NSMaxRange(range) - openingCount, length: openingCount)
        ]
    }

    private static func fencedBlockMarkers(in range: NSRange, source: String) -> [NSRange] {
        let nsSource = source as NSString
        let value = nsSource.substring(with: range) as NSString
        var markers: [NSRange] = []
        let firstLine = value.lineRange(for: NSRange(location: 0, length: 0))
        if value.substring(with: firstLine).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```") ||
            value.substring(with: firstLine).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("~~~") {
            markers.append(NSRange(location: range.location + firstLine.location, length: firstLine.length))
        }
        if value.length > 0 {
            let lastLocation = max(0, value.length - 1)
            let lastLine = value.lineRange(for: NSRange(location: lastLocation, length: 0))
            let trimmed = value.substring(with: lastLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                markers.append(NSRange(location: range.location + lastLine.location, length: lastLine.length))
            }
        }
        return markers
    }

    private static func linePrefixRanges(in range: NSRange, source: String, pattern: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let value = (source as NSString).substring(with: range)
        return regex.matches(in: value, range: NSRange(location: 0, length: (value as NSString).length)).map {
            NSRange(location: range.location + $0.range.location, length: $0.range.length)
        }
    }

    private static func firstLinePrefixRange(in range: NSRange, source: String, pattern: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let value = (source as NSString).substring(with: range) as NSString
        let firstLine = value.lineRange(for: NSRange(location: 0, length: 0))
        guard let match = regex.firstMatch(in: value as String, range: firstLine) else { return [] }
        return [NSRange(location: range.location + match.range.location, length: match.range.length)]
    }

    private static func taskItems(in source: String, excluding excludedRanges: [NSRange]) -> [MarkdownTaskItem] {
        let pattern = #"^(\s*[-+*]\s+)\[([ xX])\](\s+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let nsSource = source as NSString
        return regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)).compactMap { match in
            guard !excludedRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else {
                return nil
            }
            let lineRange = nsSource.lineRange(for: match.range)
            let stateRange = match.range(at: 2)
            let state = nsSource.substring(with: stateRange).lowercased()
            return MarkdownTaskItem(
                itemRange: lineRange,
                markerRange: match.range,
                stateRange: stateRange,
                isChecked: state == "x"
            )
        }
    }

    private static func customBlockSpans(
        in source: String,
        excluding excludedRanges: [NSRange]
    ) -> [MarkdownPresentationSpan] {
        var spans: [MarkdownPresentationSpan] = []
        let nsSource = source as NSString

        if let regex = try? NSRegularExpression(
            pattern: #"(?ms)^\$\$\s*\n.*?^\$\$\s*$"#
        ) {
            for match in regex.matches(in: source, range: NSRange(location: 0, length: nsSource.length)) {
                guard !excludedRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else {
                    continue
                }
                let firstLine = nsSource.lineRange(for: NSRange(location: match.range.location, length: 0))
                let lastLocation = max(match.range.location, NSMaxRange(match.range) - 1)
                let lastLine = nsSource.lineRange(for: NSRange(location: lastLocation, length: 0))
                spans.append(MarkdownPresentationSpan(
                    kind: .mathBlock,
                    range: match.range,
                    markerRanges: [firstLine, lastLine]
                ))
            }
        }

        if source.hasPrefix("---\n"), let regex = try? NSRegularExpression(
            pattern: #"(?ms)\A---\s*\n.*?^---\s*$"#
        ), let match = regex.firstMatch(in: source, range: NSRange(location: 0, length: nsSource.length)) {
            spans.append(MarkdownPresentationSpan(kind: .frontMatter, range: match.range, markerRanges: []))
        }
        return spans
    }

    private static func highlightSpans(in source: String, excluding excludedRanges: [NSRange]) -> [MarkdownPresentationSpan] {
        guard let regex = try? NSRegularExpression(pattern: #"==([^=\n]+)=="#) else { return [] }
        let sourceRange = NSRange(location: 0, length: (source as NSString).length)
        return regex.matches(in: source, range: sourceRange).compactMap { match in
            guard !excludedRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else {
                return nil
            }
            return MarkdownPresentationSpan(
                kind: .highlight,
                range: match.range,
                markerRanges: [
                    NSRange(location: match.range.location, length: 2),
                    NSRange(location: NSMaxRange(match.range) - 2, length: 2)
                ]
            )
        }
    }

    private static func parseTable(in range: NSRange, source: String) -> MarkdownTableItem? {
        let value = (source as NSString).substring(with: range)
        var lines = value.components(separatedBy: .newlines)
        lines.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard lines.count >= 2 else { return nil }
        let rows = lines.enumerated().compactMap { index, line -> [String]? in
            if index == 1 { return nil }
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") { trimmed.removeFirst() }
            if trimmed.hasSuffix("|") { trimmed.removeLast() }
            return trimmed.split(separator: "|", omittingEmptySubsequences: false).map {
                stripInlineMarkers(String($0).trimmingCharacters(in: .whitespaces))
            }
        }
        return rows.isEmpty ? nil : MarkdownTableItem(range: range, rows: rows)
    }

    private static func stripInlineMarkers(_ value: String) -> String {
        value
            .replacingOccurrences(of: #"!?(?:\[)([^\]]+)(?:\]\([^\)]+\))"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*|__|~~|==|`"#, with: "", options: .regularExpression)
    }

    private static func slugify(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let slug = folded
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "section" : slug
    }
}

private struct SourceRangeMapper {
    private struct Line {
        let startIndex: String.Index
        let endIndex: String.Index
        let utf16Offset: Int
    }

    private let source: String
    private let lines: [Line]

    init(source: String) {
        self.source = source
        var result: [Line] = []
        var lineStart = source.startIndex
        var utf16Offset = 0
        var index = source.startIndex
        while index < source.endIndex {
            if source[index] == "\n" {
                result.append(Line(startIndex: lineStart, endIndex: index, utf16Offset: utf16Offset))
                let next = source.index(after: index)
                utf16Offset += source[lineStart..<next].utf16.count
                lineStart = next
            }
            index = source.index(after: index)
        }
        result.append(Line(startIndex: lineStart, endIndex: source.endIndex, utf16Offset: utf16Offset))
        lines = result
    }

    func nsRange(_ range: SourceRange?) -> NSRange? {
        guard let range,
              let lower = utf16Offset(for: range.lowerBound),
              let upper = utf16Offset(for: range.upperBound),
              upper >= lower else { return nil }
        return NSRange(location: lower, length: upper - lower)
    }

    private func utf16Offset(for location: SourceLocation) -> Int? {
        let lineIndex = location.line - 1
        guard lines.indices.contains(lineIndex) else { return nil }
        let line = lines[lineIndex]
        let utf8 = source.utf8
        guard let utf8Start = line.startIndex.samePosition(in: utf8),
              let utf8End = line.endIndex.samePosition(in: utf8) else { return nil }
        let available = utf8.distance(from: utf8Start, to: utf8End)
        let byteOffset = min(max(0, location.column - 1), available)
        let target = utf8.index(utf8Start, offsetBy: byteOffset)
        guard let stringIndex = target.samePosition(in: source) else { return nil }
        return line.utf16Offset + source[line.startIndex..<stringIndex].utf16.count
    }
}
