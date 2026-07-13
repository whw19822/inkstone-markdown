import AppKit

enum SyntaxHighlighter {
    static func apply(
        to textView: NSTextView,
        appearance: NSAppearance
    ) {
        guard let storage = textView.textStorage,
              let layoutManager = textView.layoutManager else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return }
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let marker = isDark ? NSColor(calibratedWhite: 0.56, alpha: 1) : NSColor(calibratedWhite: 0.53, alpha: 1)
        let accent = isDark ? NSColor(calibratedRed: 0.91, green: 0.55, blue: 0.38, alpha: 1) : NSColor(calibratedRed: 0.62, green: 0.27, blue: 0.13, alpha: 1)
        let code = isDark ? NSColor(calibratedRed: 0.84, green: 0.67, blue: 0.50, alpha: 1) : NSColor(calibratedRed: 0.51, green: 0.27, blue: 0.14, alpha: 1)

        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: fullRange)

        apply(#"(?m)^(#{1,6})(\s+)(.+)$"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: marker], forCharacterRange: NSUnionRange(match.range(at: 1), match.range(at: 2)))
        }
        apply(#"(?m)^\s*(>|[-+*]|\d+[.)])\s+"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: accent], forCharacterRange: match.range)
        }
        apply(#"(?m)^\s*[-+*]\s+\[([ xX])\]"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: accent], forCharacterRange: match.range)
        }
        apply(#"(?s)```.*?```|~~~.*?~~~"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([
                .foregroundColor: code,
                .backgroundColor: isDark ? NSColor.white.withAlphaComponent(0.035) : NSColor.black.withAlphaComponent(0.035)
            ], forCharacterRange: match.range)
        }
        apply(#"`[^`\n]+`"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: code], forCharacterRange: match.range)
        }
        apply(#"\*\*[^*\n]+\*\*|__[^_\n]+__"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: NSColor.labelColor], forCharacterRange: match.range)
        }
        apply(#"(?<!\*)\*[^*\n]+\*(?!\*)|(?<!_)_[^_\n]+_(?!_)"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: NSColor.labelColor], forCharacterRange: match.range)
        }
        apply(#"!?\[[^\]]*\]\([^\)]+\)"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([
                .foregroundColor: accent,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ], forCharacterRange: match.range)
        }
        apply(#"(?m)^\s*(---+|___+|\*\*\*+)\s*$"#, to: storage) { match in
            layoutManager.addTemporaryAttributes([.foregroundColor: marker], forCharacterRange: match.range)
        }
    }

    private static func apply(
        _ pattern: String,
        to storage: NSTextStorage,
        block: (NSTextCheckingResult) -> Void
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let range = NSRange(location: 0, length: storage.length)
        regex.enumerateMatches(in: storage.string, range: range) { match, _, _ in
            if let match { block(match) }
        }
    }
}
