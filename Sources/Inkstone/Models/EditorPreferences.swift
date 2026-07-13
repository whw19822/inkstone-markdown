import AppKit
import Foundation
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum EditorTypeface: String, CaseIterable, Identifiable {
    case system
    case serif
    case monospaced

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    func font(size: CGFloat) -> NSFont {
        switch self {
        case .system: .systemFont(ofSize: size)
        case .serif: NSFont(name: "New York", size: size) ?? .systemFont(ofSize: size)
        case .monospaced: .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }
}

@MainActor
final class EditorPreferences: ObservableObject {
    private enum Key {
        static let theme = "theme"
        static let editorFontSize = "editorFontSize"
        static let typeface = "typeface"
        static let lineHeight = "lineHeight"
        static let spellCheck = "spellCheck"
        static let showLineNumbers = "showLineNumbers"
        static let synchronizedScrolling = "synchronizedScrolling"
    }

    @Published var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Key.theme) } }
    @Published var editorFontSize: Double { didSet { defaults.set(editorFontSize, forKey: Key.editorFontSize) } }
    @Published var typeface: EditorTypeface { didSet { defaults.set(typeface.rawValue, forKey: Key.typeface) } }
    @Published var lineHeight: Double { didSet { defaults.set(lineHeight, forKey: Key.lineHeight) } }
    @Published var spellCheck: Bool { didSet { defaults.set(spellCheck, forKey: Key.spellCheck) } }
    @Published var showLineNumbers: Bool { didSet { defaults.set(showLineNumbers, forKey: Key.showLineNumbers) } }
    @Published var synchronizedScrolling: Bool { didSet { defaults.set(synchronizedScrolling, forKey: Key.synchronizedScrolling) } }

    private let defaults = UserDefaults.standard

    init() {
        theme = AppTheme(rawValue: defaults.string(forKey: Key.theme) ?? "system") ?? .system
        let storedSize = defaults.double(forKey: Key.editorFontSize)
        editorFontSize = storedSize == 0 ? 16 : storedSize
        typeface = EditorTypeface(rawValue: defaults.string(forKey: Key.typeface) ?? "system") ?? .system
        let storedLineHeight = defaults.double(forKey: Key.lineHeight)
        lineHeight = storedLineHeight == 0 ? 1.55 : storedLineHeight
        spellCheck = defaults.object(forKey: Key.spellCheck) as? Bool ?? true
        showLineNumbers = defaults.bool(forKey: Key.showLineNumbers)
        synchronizedScrolling = defaults.object(forKey: Key.synchronizedScrolling) as? Bool ?? true
    }
}
