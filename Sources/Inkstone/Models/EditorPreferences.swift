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

enum AppLaunchBehavior: String, CaseIterable, Identifiable {
    case restoreLastSession
    case openRecentWorkspace
    case showWelcome

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restoreLastSession: "Restore Last Session"
        case .openRecentWorkspace: "Open Recent Workspace"
        case .showWelcome: "Show Welcome"
        }
    }

    var description: String {
        switch self {
        case .restoreLastSession:
            "Reopen the previous workspace, documents, and selected tab."
        case .openRecentWorkspace:
            "Open the most recent workspace without reopening document tabs."
        case .showWelcome:
            "Start with a clean window and choose what to open."
        }
    }
}

struct ReaderChromePreferences: Equatable {
    let showsSidebar: Bool
    let showsOutline: Bool
    let showsDocumentTabs: Bool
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
        static let defaultDocumentLayout = "defaultDocumentLayout"
        static let autosaveEnabled = "autosaveEnabled"
        static let autosaveDelay = "autosaveDelay"
        static let launchBehavior = "launchBehavior"
        static let readerShowsSidebar = "readerShowsSidebar"
        static let readerShowsOutline = "readerShowsOutline"
        static let readerShowsDocumentTabs = "readerShowsDocumentTabs"
    }

    static let autosaveDelayRange = 0.5...5.0

    @Published var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Key.theme) } }
    @Published var editorFontSize: Double { didSet { defaults.set(editorFontSize, forKey: Key.editorFontSize) } }
    @Published var typeface: EditorTypeface { didSet { defaults.set(typeface.rawValue, forKey: Key.typeface) } }
    @Published var lineHeight: Double { didSet { defaults.set(lineHeight, forKey: Key.lineHeight) } }
    @Published var spellCheck: Bool { didSet { defaults.set(spellCheck, forKey: Key.spellCheck) } }
    @Published var showLineNumbers: Bool { didSet { defaults.set(showLineNumbers, forKey: Key.showLineNumbers) } }
    @Published var synchronizedScrolling: Bool { didSet { defaults.set(synchronizedScrolling, forKey: Key.synchronizedScrolling) } }
    @Published var defaultDocumentLayout: EditorLayout {
        didSet { defaults.set(defaultDocumentLayout.rawValue, forKey: Key.defaultDocumentLayout) }
    }
    @Published var autosaveEnabled: Bool { didSet { defaults.set(autosaveEnabled, forKey: Key.autosaveEnabled) } }
    @Published var autosaveDelay: Double {
        didSet { defaults.set(autosaveDelay, forKey: Key.autosaveDelay) }
    }
    @Published var launchBehavior: AppLaunchBehavior {
        didSet { defaults.set(launchBehavior.rawValue, forKey: Key.launchBehavior) }
    }
    @Published var readerShowsSidebar: Bool {
        didSet { defaults.set(readerShowsSidebar, forKey: Key.readerShowsSidebar) }
    }
    @Published var readerShowsOutline: Bool {
        didSet { defaults.set(readerShowsOutline, forKey: Key.readerShowsOutline) }
    }
    @Published var readerShowsDocumentTabs: Bool {
        didSet { defaults.set(readerShowsDocumentTabs, forKey: Key.readerShowsDocumentTabs) }
    }

    var autosaveDelayNanoseconds: UInt64 {
        UInt64(autosaveDelay * 1_000_000_000)
    }

    var readerChrome: ReaderChromePreferences {
        ReaderChromePreferences(
            showsSidebar: readerShowsSidebar,
            showsOutline: readerShowsOutline,
            showsDocumentTabs: readerShowsDocumentTabs
        )
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = AppTheme(rawValue: defaults.string(forKey: Key.theme) ?? "system") ?? .system

        let storedSize = defaults.double(forKey: Key.editorFontSize)
        editorFontSize = storedSize == 0 ? 16 : storedSize
        typeface = EditorTypeface(rawValue: defaults.string(forKey: Key.typeface) ?? "system") ?? .system

        let storedLineHeight = defaults.double(forKey: Key.lineHeight)
        lineHeight = storedLineHeight == 0 ? 1.55 : storedLineHeight
        spellCheck = defaults.object(forKey: Key.spellCheck) as? Bool ?? true
        showLineNumbers = defaults.bool(forKey: Key.showLineNumbers)
        synchronizedScrolling = defaults.object(forKey: Key.synchronizedScrolling) as? Bool ?? true

        defaultDocumentLayout = EditorLayout(
            rawValue: defaults.string(forKey: Key.defaultDocumentLayout) ?? "editor"
        ) ?? .editor
        autosaveEnabled = defaults.object(forKey: Key.autosaveEnabled) as? Bool ?? true

        let storedAutosaveDelay = defaults.double(forKey: Key.autosaveDelay)
        let preferredAutosaveDelay = storedAutosaveDelay == 0 ? 1.2 : storedAutosaveDelay
        autosaveDelay = min(max(preferredAutosaveDelay, Self.autosaveDelayRange.lowerBound), Self.autosaveDelayRange.upperBound)

        launchBehavior = AppLaunchBehavior(
            rawValue: defaults.string(forKey: Key.launchBehavior) ?? "restoreLastSession"
        ) ?? .restoreLastSession
        readerShowsSidebar = defaults.object(forKey: Key.readerShowsSidebar) as? Bool ?? false
        readerShowsOutline = defaults.object(forKey: Key.readerShowsOutline) as? Bool ?? false
        readerShowsDocumentTabs = defaults.object(forKey: Key.readerShowsDocumentTabs) as? Bool ?? false
    }
}
