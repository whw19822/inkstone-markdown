import Foundation

@MainActor
final class MarkdownDocument: ObservableObject, Identifiable {
    enum AutosaveState: Equatable {
        case idle
        case scheduled
        case saving
        case saved(Date)
        case blockedByExternalChange
        case failed(String)
    }

    enum ExternalChangeState: Equatable {
        case none
        case reloaded(Date)
        case modifiedExternally
        case deletedExternally
    }

    enum RecoveryState: Equatable {
        case none
        case restored(Date)
    }

    let id: UUID
    @Published var text: String
    @Published private(set) var savedText: String
    @Published var url: URL?
    @Published var displayName: String
    @Published var cursor: CursorMetrics = .empty
    @Published private(set) var autosaveState: AutosaveState = .idle
    @Published private(set) var externalChangeState: ExternalChangeState = .none
    @Published private(set) var recoveryState: RecoveryState = .none

    /// Captured independently from the local editor text so a conflict resolver can
    /// show or preserve both versions without another disk read.
    @Published private(set) var externalVersionText: String?

    var isDirty: Bool { text != savedText || externalChangeState == .deletedExternally }
    var hasExternalConflict: Bool {
        externalChangeState == .modifiedExternally || externalChangeState == .deletedExternally
    }
    var directoryURL: URL? { url?.deletingLastPathComponent() }

    init(
        id: UUID = UUID(),
        url: URL?,
        text: String,
        savedText: String? = nil,
        displayName: String? = nil
    ) {
        self.id = id
        self.url = url
        self.text = text
        self.savedText = savedText ?? text
        self.displayName = displayName ?? url?.lastPathComponent ?? "Untitled.md"
    }

    func markSaved(at url: URL? = nil) {
        if let url {
            self.url = url
            displayName = url.lastPathComponent
        }
        savedText = text
        externalVersionText = nil
        externalChangeState = .none
        recoveryState = .none
        autosaveState = .saved(Date())
        objectWillChange.send()
    }

    func markAutosaveScheduled() {
        autosaveState = hasExternalConflict ? .blockedByExternalChange : .scheduled
    }

    func markAutosaveStarted() {
        autosaveState = .saving
    }

    func markRecoverySnapshotSaved(at date: Date = Date()) {
        autosaveState = .saved(date)
    }

    func markAutosaveFailed(_ error: Error) {
        autosaveState = .failed(error.localizedDescription)
    }

    func markRestored(at date: Date) {
        recoveryState = .restored(date)
    }

    func replaceWithExternalText(_ externalText: String, at date: Date = Date()) {
        text = externalText
        savedText = externalText
        externalVersionText = nil
        externalChangeState = .reloaded(date)
        recoveryState = .none
        autosaveState = .idle
    }

    func markExternalConflict(externalText: String?) {
        externalVersionText = externalText
        externalChangeState = externalText == nil ? .deletedExternally : .modifiedExternally
        autosaveState = .blockedByExternalChange
    }

    func updateURLAfterExternalMove(_ newURL: URL) {
        url = newURL.standardizedFileURL
        displayName = newURL.lastPathComponent
    }

    /// Accepts the disk revision as the new editing baseline while retaining the
    /// current local text. This is useful for an explicit merge workflow.
    func acceptExternalBaseline(_ externalText: String) {
        savedText = externalText
        externalVersionText = nil
        externalChangeState = .none
        autosaveState = .idle
    }

}

struct CursorMetrics: Equatable {
    var line: Int
    var column: Int
    var words: Int
    var characters: Int
    var selectionLength: Int

    static let empty = CursorMetrics(line: 1, column: 1, words: 0, characters: 0, selectionLength: 0)
}

struct MarkdownHeading: Identifiable, Equatable {
    let id: String
    let level: Int
    let title: String
    let sourceRange: NSRange
}

struct FileNode: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let isDirectory: Bool
    var children: [FileNode]?

    var name: String { url.lastPathComponent }
}

enum EditorLayout: String, CaseIterable, Identifiable {
    case editor
    case split
    case preview

    var id: String { rawValue }
    var title: String {
        switch self {
        case .editor: "Editor"
        case .split: "Split"
        case .preview: "Reader"
        }
    }

    var symbol: String {
        switch self {
        case .editor: "square.and.pencil"
        case .split: "rectangle.split.2x1"
        case .preview: "book.pages"
        }
    }
}
