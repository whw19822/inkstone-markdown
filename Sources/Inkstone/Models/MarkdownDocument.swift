import Foundation

@MainActor
final class MarkdownDocument: ObservableObject, Identifiable {
    let id = UUID()
    @Published var text: String
    @Published private(set) var savedText: String
    @Published var url: URL?
    @Published var displayName: String
    @Published var cursor: CursorMetrics = .empty

    var isDirty: Bool { text != savedText }
    var directoryURL: URL? { url?.deletingLastPathComponent() }

    init(url: URL?, text: String, displayName: String? = nil) {
        self.url = url
        self.text = text
        self.savedText = text
        self.displayName = displayName ?? url?.lastPathComponent ?? "Untitled.md"
    }

    func markSaved(at url: URL? = nil) {
        if let url {
            self.url = url
            displayName = url.lastPathComponent
        }
        savedText = text
        objectWillChange.send()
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
