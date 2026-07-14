import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published var rootURL: URL?
    @Published var fileTree: [FileNode] = []
    @Published private(set) var directoryContents: [String: [FileNode]] = [:]
    @Published private(set) var loadingDirectoryPaths: Set<String> = []
    @Published private(set) var expandedDirectoryPaths: Set<String> = []
    @Published private(set) var isLoadingWorkspaceTree = false
    @Published var workspaceSearchQuery = "" {
        didSet { scheduleWorkspaceSearch() }
    }
    @Published private(set) var workspaceSearchResults: [WorkspaceSearchResult] = []
    @Published private(set) var isIndexingWorkspace = false
    @Published private(set) var indexedDocumentCount = 0
    @Published var isQuickOpenPresented = false
    @Published var openDocuments: [MarkdownDocument] = []
    @Published var selectedDocumentID: UUID? {
        didSet { scheduleSessionPersistence() }
    }
    @Published var layout: EditorLayout = .split {
        didSet { scheduleSessionPersistence() }
    }
    @Published var showsOutline = true {
        didSet { scheduleSessionPersistence() }
    }
    @Published var columnVisibility: NavigationSplitViewVisibility = .all
    @Published var errorMessage: String?

    private var pdfExporter: PDFExporter?
    private var accessedURLs: Set<URL> = []
    private let preferences: EditorPreferences?
    private let documentSafety: DocumentSafetyService?
    private let workspaceIndex = WorkspaceIndexService()
    private var documentObservers: [UUID: AnyCancellable] = [:]
    private var recoveryTasks: [UUID: Task<Void, Never>] = [:]
    private var autosaveTasks: [UUID: Task<Void, Never>] = [:]
    private var sessionTask: Task<Void, Never>?
    private var rootLoadTask: Task<Void, Never>?
    private var directoryLoadTasks: [String: Task<Void, Never>] = [:]
    private var indexTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var indexGeneration = UUID()
    private var indexedEntries: [WorkspaceIndexEntry] = []
    private var documentsIgnoringTextChanges: Set<UUID> = []
    private var isRestoringSession = false

    private static let recoveryDelayNanoseconds: UInt64 = 250_000_000
    private static let defaultAutosaveDelayNanoseconds: UInt64 = 1_200_000_000
    private static let sessionDelayNanoseconds: UInt64 = 150_000_000
    private static let expansionDefaultsKey = "workspaceExpandedDirectories"

    var selectedDocument: MarkdownDocument? {
        guard let selectedDocumentID else { return nil }
        return openDocuments.first { $0.id == selectedDocumentID }
    }

    var recentWorkspaces: [URL] {
        let paths = UserDefaults.standard.stringArray(forKey: "recentWorkspaces") ?? []
        return paths.map(URL.init(fileURLWithPath:)).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    convenience init() {
        self.init(preferences: EditorPreferences(), documentSafety: nil, restoresState: true)
    }

    /// The injectable service and state-restoration switch keep persistence behavior
    /// testable without reading or mutating a person's real Inkstone session.
    convenience init(documentSafety injectedDocumentSafety: DocumentSafetyService?, restoresState: Bool) {
        self.init(preferences: nil, documentSafety: injectedDocumentSafety, restoresState: restoresState)
    }

    init(
        preferences: EditorPreferences?,
        documentSafety injectedDocumentSafety: DocumentSafetyService?,
        restoresState: Bool
    ) {
        self.preferences = preferences
        if let injectedDocumentSafety {
            documentSafety = injectedDocumentSafety
        } else {
            do {
                documentSafety = try DocumentSafetyService()
            } catch {
                documentSafety = nil
                errorMessage = error.localizedDescription
            }
        }

        guard restoresState else { return }
        if let preferences {
            switch preferences.launchBehavior {
            case .restoreLastSession:
                if !restorePreviousSession(), let recent = recentWorkspaces.first {
                    openWorkspace(recent)
                }
            case .openRecentWorkspace:
                if let recent = recentWorkspaces.first {
                    openWorkspace(recent)
                }
            case .showWelcome:
                break
            }
        } else if !restorePreviousSession(), let recent = recentWorkspaces.first {
            // Compatibility for focused model regressions that predate launch preferences.
            openWorkspace(recent)
        }
    }

    deinit {
        sessionTask?.cancel()
        rootLoadTask?.cancel()
        directoryLoadTasks.values.forEach { $0.cancel() }
        indexTask?.cancel()
        searchTask?.cancel()
        recoveryTasks.values.forEach { $0.cancel() }
        autosaveTasks.values.forEach { $0.cancel() }
        for url in accessedURLs {
            url.stopAccessingSecurityScopedResource()
        }
    }

    func newDocument() {
        guard rootURL != nil else {
            newUntitledDocument()
            return
        }
        createFileInWorkspace()
    }

    /// Creates an intentionally pathless draft. Normal New Document commands use
    /// this only when there is no active workspace; callers that explicitly need a
    /// recovery-backed draft can still request one while a workspace is open.
    func newUntitledDocument() {
        let document = MarkdownDocument(url: nil, text: "")
        openDocuments.append(document)
        registerDocument(document)
        selectedDocumentID = document.id
        persistRecovery(for: document)
        persistSessionNow()
    }

    func chooseDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = markdownContentTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            panel.urls.forEach(openDocument)
        }
    }

    func chooseWorkspace() {
        let panel = NSOpenPanel()
        panel.title = "Open Markdown Workspace"
        panel.prompt = "Open Workspace"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            openWorkspace(url)
        }
    }

    func openFromExternalEvent(_ url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
        if isDirectory.boolValue {
            openWorkspace(url)
            return
        }

        openDocument(url)
        if selectedDocument?.url?.standardizedFileURL == url.standardizedFileURL {
            let preferredLayout = preferences?.defaultDocumentLayout ?? .editor
            layout = preferredLayout
            if preferredLayout == .preview {
                columnVisibility = preferences?.readerShowsSidebar == true ? .all : .detailOnly
            } else {
                columnVisibility = .all
            }
        }
    }

    func openWorkspace(_ url: URL) {
        startAccessing(url)
        let standardizedURL = url.standardizedFileURL
        if rootURL != standardizedURL {
            resetWorkspaceNavigation(for: standardizedURL)
        }
        rootURL = standardizedURL
        refreshFileTree()
        rememberWorkspace(standardizedURL)
        persistSessionNow()
    }

    func openDocument(_ url: URL) {
        if let existing = openDocuments.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
            selectedDocumentID = existing.id
            return
        }

        startAccessing(url)
        do {
            let text = try documentSafety?.readText(from: url) ?? String(contentsOf: url, encoding: .utf8)
            let document = MarkdownDocument(url: url.standardizedFileURL, text: text)
            openDocuments.append(document)
            registerDocument(document)
            selectedDocumentID = document.id
            persistRecovery(for: document)
            persistSessionNow()
        } catch {
            errorMessage = "Could not open \(url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    func select(_ document: MarkdownDocument) {
        selectedDocumentID = document.id
    }

    func selectDocument(at index: Int) {
        guard openDocuments.indices.contains(index) else { return }
        selectedDocumentID = openDocuments[index].id
    }

    func closeSelectedDocument() {
        guard let selectedDocument else { return }
        close(selectedDocument)
    }

    func close(_ document: MarkdownDocument) {
        if document.isDirty {
            let alert = NSAlert()
            alert.messageText = "Save changes to \(document.displayName)?"
            alert.informativeText = "Your changes will be lost if you close without saving."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Don’t Save")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                guard save(document) else { return }
            case .alertSecondButtonReturn:
                return
            default:
                break
            }
        }

        guard let index = openDocuments.firstIndex(where: { $0.id == document.id }) else { return }
        recoveryTasks.removeValue(forKey: document.id)?.cancel()
        autosaveTasks.removeValue(forKey: document.id)?.cancel()
        documentObservers.removeValue(forKey: document.id)?.cancel()
        documentSafety?.stopMonitoring(documentID: document.id)
        documentSafety?.removeRecovery(for: document.id)
        openDocuments.remove(at: index)
        if selectedDocumentID == document.id {
            if openDocuments.indices.contains(index) {
                selectedDocumentID = openDocuments[index].id
            } else {
                selectedDocumentID = openDocuments.last?.id
            }
        }
        persistSessionNow()
    }

    func saveSelected() {
        guard let selectedDocument else { return }
        _ = save(selectedDocument)
    }

    @discardableResult
    func save(_ document: MarkdownDocument, showErrors: Bool = true) -> Bool {
        guard let url = document.url else {
            return saveAs(document)
        }
        do {
            if let documentSafety {
                switch try documentSafety.writeText(
                    document.text,
                    to: url,
                    replacingExpectedText: document.savedText
                ) {
                case .written:
                    document.markSaved()
                case .changedOnDisk(let externalText):
                    if externalText == document.text {
                        document.markSaved()
                    } else if document.isDirty {
                        recordExternalConflict(for: document, externalText: externalText, notifyUser: showErrors)
                        return false
                    } else {
                        replaceDocumentText(document, withExternalText: externalText)
                    }
                case .missing:
                    recordExternalConflict(for: document, externalText: nil, notifyUser: showErrors)
                    return false
                }
            } else {
                try document.text.write(to: url, atomically: true, encoding: .utf8)
                document.markSaved()
            }
            persistRecovery(for: document)
            persistSessionNow()
            refreshFileTree()
            return true
        } catch {
            document.markAutosaveFailed(error)
            persistRecovery(for: document)
            if showErrors {
                errorMessage = "Could not save \(document.displayName): \(error.localizedDescription)"
            }
            return false
        }
    }

    func saveSelectedAs() {
        guard let selectedDocument else { return }
        _ = saveAs(selectedDocument)
    }

    @discardableResult
    private func saveAs(_ document: MarkdownDocument) -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = markdownContentTypes
        panel.nameFieldStringValue = document.displayName
        panel.canCreateDirectories = true
        if let directory = document.directoryURL ?? rootURL {
            panel.directoryURL = directory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            var destination = url
            if destination.pathExtension.isEmpty {
                destination.appendPathExtension("md")
            }
            if let documentSafety {
                try documentSafety.writeText(document.text, to: destination)
                documentSafety.stopMonitoring(documentID: document.id)
            } else {
                try document.text.write(to: destination, atomically: true, encoding: .utf8)
            }
            document.markSaved(at: destination)
            monitorDocument(document)
            persistRecovery(for: document)
            persistSessionNow()
            refreshFileTree()
            return true
        } catch {
            errorMessage = "Could not save the document: \(error.localizedDescription)"
            return false
        }
    }

    /// Resolves a conflict in favor of the version currently on disk.
    @discardableResult
    func reloadFromDisk(_ document: MarkdownDocument) -> Bool {
        guard let url = document.url else { return false }
        do {
            let externalText = try documentSafety?.readText(from: url) ?? String(contentsOf: url, encoding: .utf8)
            replaceDocumentText(document, withExternalText: externalText)
            persistRecovery(for: document)
            return true
        } catch {
            errorMessage = "Could not reload \(document.displayName): \(error.localizedDescription)"
            return false
        }
    }

    /// Resolves a conflict in favor of the editor version. This API is intentionally
    /// explicit: normal manual saves and autosaves never overwrite an external edit.
    @discardableResult
    func overwriteExternalChanges(withLocalVersionOf document: MarkdownDocument) -> Bool {
        guard let url = document.url else { return saveAs(document) }
        do {
            if let documentSafety {
                try documentSafety.writeText(document.text, to: url)
            } else {
                try document.text.write(to: url, atomically: true, encoding: .utf8)
            }
            document.markSaved()
            persistRecovery(for: document)
            refreshFileTree()
            return true
        } catch {
            document.markAutosaveFailed(error)
            persistRecovery(for: document)
            errorMessage = "Could not replace \(document.displayName): \(error.localizedDescription)"
            return false
        }
    }

    /// Resolves a conflict with caller-provided merged content while still checking
    /// that the external version has not changed again before the write.
    @discardableResult
    func saveMergedText(_ mergedText: String, for document: MarkdownDocument) -> Bool {
        guard let externalText = document.externalVersionText else { return false }
        documentsIgnoringTextChanges.insert(document.id)
        document.text = mergedText
        document.acceptExternalBaseline(externalText)
        documentsIgnoringTextChanges.remove(document.id)
        persistRecovery(for: document)
        return save(document)
    }

    @discardableResult
    func createFileInWorkspace(in directory: URL? = nil) -> Bool {
        guard let targetDirectory = directory ?? rootURL else {
            newUntitledDocument()
            return true
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            errorMessage = "Could not create a new file because \(targetDirectory.lastPathComponent) is not an available folder."
            return false
        }

        let candidate = uniqueNewDocumentURL(in: targetDirectory)
        do {
            let initialText = ""
            if let documentSafety {
                try documentSafety.writeText(initialText, to: candidate)
            } else {
                try initialText.write(to: candidate, atomically: true, encoding: .utf8)
            }
            refreshFileTree()
            openNewWorkspaceDocument(at: candidate, text: initialText)
            return true
        } catch {
            errorMessage = "Could not create \(candidate.lastPathComponent): \(error.localizedDescription)"
            return false
        }
    }

    private func uniqueNewDocumentURL(in directory: URL) -> URL {
        let baseName = "Untitled"
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension("md")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(baseName) \(suffix)")
                .appendingPathExtension("md")
            suffix += 1
        }
        return candidate
    }

    private func openNewWorkspaceDocument(at url: URL, text: String) {
        startAccessing(url)
        let document = MarkdownDocument(url: url.standardizedFileURL, text: text)
        openDocuments.append(document)
        registerDocument(document)
        selectedDocumentID = document.id
        persistRecovery(for: document)
        persistSessionNow()
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func moveToTrash(_ node: FileNode) {
        let alert = NSAlert()
        alert.messageText = "Move \(node.name) to Trash?"
        alert.informativeText = node.isDirectory ? "This folder and its contents will be moved to the Trash." : "You can recover it from the Trash."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            _ = try FileManager.default.trashItem(at: node.url, resultingItemURL: nil)
            if let document = openDocuments.first(where: { $0.url == node.url }) {
                close(document)
            }
            refreshFileTree()
        } catch {
            errorMessage = "Could not move \(node.name) to Trash: \(error.localizedDescription)"
        }
    }

    func rename(_ node: FileNode) {
        let field = NSTextField(string: node.name)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        let alert = NSAlert()
        alert.messageText = "Rename \(node.isDirectory ? "Folder" : "File")"
        alert.informativeText = "Enter a new name."
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let newName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != node.name else { return }
        let destination = node.url.deletingLastPathComponent().appendingPathComponent(newName)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            errorMessage = "An item named \(newName) already exists."
            return
        }
        do {
            try FileManager.default.moveItem(at: node.url, to: destination)
            let oldPath = node.url.path
            for document in openDocuments {
                guard let documentURL = document.url else { continue }
                if documentURL.path == oldPath {
                    document.updateURLAfterExternalMove(destination)
                    monitorDocument(document)
                    persistRecovery(for: document)
                } else if node.isDirectory, documentURL.path.hasPrefix(oldPath + "/") {
                    let suffix = String(documentURL.path.dropFirst(oldPath.count + 1))
                    let movedURL = destination.appendingPathComponent(suffix)
                    document.updateURLAfterExternalMove(movedURL)
                    monitorDocument(document)
                    persistRecovery(for: document)
                }
            }
            refreshFileTree()
            persistSessionNow()
        } catch {
            errorMessage = "Could not rename \(node.name): \(error.localizedDescription)"
        }
    }

    func refreshFileTree() {
        guard let rootURL else {
            cancelWorkspaceNavigationTasks()
            fileTree = []
            directoryContents = [:]
            indexedEntries = []
            workspaceSearchResults = []
            indexedDocumentCount = 0
            isIndexingWorkspace = false
            return
        }

        rootLoadTask?.cancel()
        isLoadingWorkspaceTree = fileTree.isEmpty
        let requestedRoot = rootURL.standardizedFileURL
        let cachedDirectories = Array(directoryContents.keys)
        rootLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let entries = try await workspaceIndex.entries(in: requestedRoot)
                guard !Task.isCancelled, self.rootURL == requestedRoot else { return }
                self.fileTree = entries.map {
                    FileNode(url: $0.url, isDirectory: $0.isDirectory, children: nil)
                }
                self.isLoadingWorkspaceTree = false
                self.rootLoadTask = nil

                // Refresh only folders the user has already revealed. Unvisited
                // directories remain unloaded regardless of workspace depth.
                for path in cachedDirectories {
                    self.loadDirectory(URL(fileURLWithPath: path), force: true)
                }
            } catch is CancellationError {
                return
            } catch {
                guard self.rootURL == requestedRoot else { return }
                self.isLoadingWorkspaceTree = false
                self.rootLoadTask = nil
                self.errorMessage = "Could not read \(requestedRoot.lastPathComponent): \(error.localizedDescription)"
            }
        }
        scheduleWorkspaceIndexing()
    }

    func children(of directory: URL) -> [FileNode] {
        directoryContents[directory.standardizedFileURL.path] ?? []
    }

    func isLoadingDirectory(_ directory: URL) -> Bool {
        loadingDirectoryPaths.contains(directory.standardizedFileURL.path)
    }

    func isDirectoryExpanded(_ directory: URL) -> Bool {
        expandedDirectoryPaths.contains(directory.standardizedFileURL.path)
    }

    func setDirectoryExpanded(_ directory: URL, isExpanded: Bool) {
        let path = directory.standardizedFileURL.path
        if isExpanded {
            expandedDirectoryPaths.insert(path)
            loadDirectory(directory)
        } else {
            expandedDirectoryPaths.remove(path)
        }
        persistExpansionState()
    }

    func loadDirectory(_ directory: URL, force: Bool = false) {
        guard let rootURL else { return }
        let standardizedDirectory = directory.standardizedFileURL
        let path = standardizedDirectory.path
        let rootPath = rootURL.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return }
        guard force || directoryContents[path] == nil else { return }

        directoryLoadTasks[path]?.cancel()
        loadingDirectoryPaths.insert(path)
        directoryLoadTasks[path] = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let entries = try await workspaceIndex.entries(in: standardizedDirectory)
                guard !Task.isCancelled, self.rootURL == rootURL else { return }
                self.directoryContents[path] = entries.map {
                    FileNode(url: $0.url, isDirectory: $0.isDirectory, children: nil)
                }
                self.loadingDirectoryPaths.remove(path)
                self.directoryLoadTasks.removeValue(forKey: path)
            } catch is CancellationError {
                return
            } catch {
                guard self.rootURL == rootURL else { return }
                self.loadingDirectoryPaths.remove(path)
                self.directoryLoadTasks.removeValue(forKey: path)
                self.errorMessage = "Could not read \(standardizedDirectory.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    func presentQuickOpen() {
        guard rootURL != nil else {
            errorMessage = "Open a workspace before using Quick Open."
            return
        }
        columnVisibility = .all
        isQuickOpenPresented = true
        scheduleWorkspaceSearch()
    }

    func openSearchResult(_ result: WorkspaceSearchResult) {
        isQuickOpenPresented = false
        openDocument(result.url)
    }

    func exportSelectedHTML() {
        guard let document = selectedDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = document.displayName.replacingOccurrences(of: ".md", with: "") + ".html"
        panel.directoryURL = document.directoryURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let body = MarkdownRenderer.render(document.text).html
            let html = MarkdownRenderer.exportDocument(title: document.displayName, body: body)
            try html.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = "Could not export HTML: \(error.localizedDescription)"
        }
    }

    func exportSelectedPDF() {
        guard let document = selectedDocument else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = document.displayName.replacingOccurrences(of: ".md", with: "") + ".pdf"
        panel.directoryURL = document.directoryURL
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let body = MarkdownRenderer.render(document.text).html
        let html = MarkdownRenderer.exportDocument(title: document.displayName, body: body)
        let exporter = PDFExporter()
        pdfExporter = exporter
        exporter.export(html: html, baseURL: document.directoryURL, to: url) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result {
                self.errorMessage = "Could not export PDF: \(error.localizedDescription)"
            }
            self.pdfExporter = nil
        }
    }

    func toggleSidebar() {
        columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
    }

    private func registerDocument(_ document: MarkdownDocument) {
        documentObservers[document.id] = document.$text
            .dropFirst()
            .sink { [weak self, weak document] _ in
                guard let self, let document else { return }
                Task { @MainActor in
                    self.documentTextDidChange(document)
                }
            }
        monitorDocument(document)
    }

    private func monitorDocument(_ document: MarkdownDocument) {
        guard let url = document.url, let documentSafety else { return }
        documentSafety.monitor(documentID: document.id, at: url) { [weak self, weak document] event in
            Task { @MainActor in
                guard let self, let document else { return }
                self.handleExternalEvent(event, for: document)
            }
        }
    }

    private func documentTextDidChange(_ document: MarkdownDocument) {
        guard openDocuments.contains(where: { $0.id == document.id }),
              !documentsIgnoringTextChanges.contains(document.id) else { return }

        document.markAutosaveScheduled()
        recoveryTasks.removeValue(forKey: document.id)?.cancel()
        recoveryTasks[document.id] = Task { @MainActor [weak self, weak document] in
            try? await Task.sleep(nanoseconds: Self.recoveryDelayNanoseconds)
            guard !Task.isCancelled, let self, let document else { return }
            self.persistRecovery(for: document)
            document.markRecoverySnapshotSaved()
            self.recoveryTasks.removeValue(forKey: document.id)
        }

        autosaveTasks.removeValue(forKey: document.id)?.cancel()
        if preferences?.autosaveEnabled != false {
            let delay = preferences?.autosaveDelayNanoseconds ?? Self.defaultAutosaveDelayNanoseconds
            autosaveTasks[document.id] = Task { @MainActor [weak self, weak document] in
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let self, let document else { return }
                self.performAutosave(for: document)
                self.autosaveTasks.removeValue(forKey: document.id)
            }
        }
        scheduleSessionPersistence()
    }

    private func performAutosave(for document: MarkdownDocument) {
        guard openDocuments.contains(where: { $0.id == document.id }) else { return }
        persistRecovery(for: document)

        guard preferences?.autosaveEnabled != false else {
            document.markRecoverySnapshotSaved()
            return
        }

        guard document.isDirty else {
            document.markRecoverySnapshotSaved()
            return
        }
        guard document.url != nil else {
            // Untitled documents retain close confirmation semantics. Their content
            // is autosaved to recovery storage until the user chooses a real path.
            document.markRecoverySnapshotSaved()
            return
        }
        guard !document.hasExternalConflict else {
            document.markAutosaveScheduled()
            return
        }

        document.markAutosaveStarted()
        _ = save(document, showErrors: false)
    }

    private func persistRecovery(for document: MarkdownDocument) {
        guard let documentSafety else { return }
        let record = DocumentRecoveryRecord(
            id: document.id,
            url: document.url,
            securityScopedBookmark: documentSafety.securityScopedBookmark(for: document.url),
            displayName: document.displayName,
            text: document.text,
            savedText: document.savedText,
            updatedAt: Date()
        )
        do {
            try documentSafety.persistRecovery(record)
        } catch {
            document.markAutosaveFailed(error)
            errorMessage = "Recovery copy could not be saved: \(error.localizedDescription)"
        }
    }

    private func scheduleSessionPersistence() {
        guard !isRestoringSession, documentSafety != nil else { return }
        sessionTask?.cancel()
        sessionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.sessionDelayNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.persistSessionNow()
            self.sessionTask = nil
        }
    }

    private func persistSessionNow() {
        guard !isRestoringSession, let documentSafety else { return }
        openDocuments.forEach(persistRecovery)
        let session = WorkspaceSessionRecord(
            version: WorkspaceSessionRecord.currentVersion,
            documentIDs: openDocuments.map(\.id),
            selectedDocumentID: selectedDocumentID,
            rootURL: rootURL,
            rootSecurityScopedBookmark: documentSafety.securityScopedBookmark(for: rootURL),
            layout: layout.rawValue,
            showsOutline: showsOutline,
            updatedAt: Date()
        )
        do {
            try documentSafety.persistSession(session)
        } catch {
            errorMessage = "The open-document session could not be saved: \(error.localizedDescription)"
        }
    }

    @discardableResult
    private func restorePreviousSession() -> Bool {
        guard let documentSafety,
              let session = documentSafety.loadSession(),
              session.version == WorkspaceSessionRecord.currentVersion else { return false }

        isRestoringSession = true
        defer {
            isRestoringSession = false
            scheduleSessionPersistence()
        }

        if let restoredRoot = documentSafety.resolveURL(
            session.rootURL,
            bookmark: session.rootSecurityScopedBookmark
        ), FileManager.default.fileExists(atPath: restoredRoot.path) {
            openWorkspace(restoredRoot)
        }

        for id in session.documentIDs {
            guard let record = documentSafety.recoveryRecord(for: id) else { continue }
            let restoredURL = documentSafety.resolveURL(record.url, bookmark: record.securityScopedBookmark)
            if let restoredURL { startAccessing(restoredURL) }

            let diskText: String?
            if let restoredURL, FileManager.default.fileExists(atPath: restoredURL.path) {
                diskText = try? documentSafety.readText(from: restoredURL)
            } else {
                diskText = nil
            }

            let document: MarkdownDocument
            if let diskText, record.text == record.savedText {
                // A clean prior tab should always open the newest disk revision.
                document = MarkdownDocument(
                    id: record.id,
                    url: restoredURL,
                    text: diskText,
                    displayName: record.displayName
                )
            } else {
                document = MarkdownDocument(
                    id: record.id,
                    url: restoredURL,
                    text: record.text,
                    savedText: record.savedText,
                    displayName: record.displayName
                )
                document.markRestored(at: record.updatedAt)

                if let diskText {
                    if diskText == record.text {
                        document.markSaved()
                    } else if diskText != record.savedText {
                        document.markExternalConflict(externalText: diskText)
                    }
                } else if restoredURL != nil {
                    document.markExternalConflict(externalText: nil)
                }
            }

            openDocuments.append(document)
            registerDocument(document)
            persistRecovery(for: document)
        }

        if let selectedID = session.selectedDocumentID,
           openDocuments.contains(where: { $0.id == selectedID }) {
            selectedDocumentID = selectedID
        } else {
            selectedDocumentID = openDocuments.first?.id
        }
        layout = EditorLayout(rawValue: session.layout) ?? .split
        showsOutline = session.showsOutline
        return rootURL != nil || !openDocuments.isEmpty
    }

    private func handleExternalEvent(_ event: DocumentFilePresenter.Event, for document: MarkdownDocument) {
        guard openDocuments.contains(where: { $0.id == document.id }) else { return }
        switch event {
        case .changed:
            inspectExternalRevision(of: document)
        case .moved(let newURL):
            startAccessing(newURL)
            document.updateURLAfterExternalMove(newURL)
            monitorDocument(document)
            persistRecovery(for: document)
            persistSessionNow()
            refreshFileTree()
        case .deleted:
            recordExternalConflict(for: document, externalText: nil, notifyUser: true)
        }
    }

    private func inspectExternalRevision(of document: MarkdownDocument) {
        guard let url = document.url else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            recordExternalConflict(for: document, externalText: nil, notifyUser: true)
            return
        }
        do {
            let externalText = try documentSafety?.readText(from: url) ?? String(contentsOf: url, encoding: .utf8)
            if externalText == document.savedText {
                if document.hasExternalConflict {
                    document.acceptExternalBaseline(externalText)
                    persistRecovery(for: document)
                    if document.isDirty {
                        documentTextDidChange(document)
                    }
                }
                return
            }

            if externalText == document.text {
                document.markSaved()
                persistRecovery(for: document)
            } else if document.isDirty {
                recordExternalConflict(for: document, externalText: externalText, notifyUser: true)
            } else {
                replaceDocumentText(document, withExternalText: externalText)
                persistRecovery(for: document)
            }
        } catch {
            errorMessage = "Could not check external changes to \(document.displayName): \(error.localizedDescription)"
        }
    }

    private func replaceDocumentText(_ document: MarkdownDocument, withExternalText externalText: String) {
        documentsIgnoringTextChanges.insert(document.id)
        document.replaceWithExternalText(externalText)
        documentsIgnoringTextChanges.remove(document.id)
    }

    private func recordExternalConflict(
        for document: MarkdownDocument,
        externalText: String?,
        notifyUser: Bool
    ) {
        document.markExternalConflict(externalText: externalText)
        persistRecovery(for: document)
        if notifyUser {
            if externalText == nil {
                errorMessage = "\(document.displayName) was deleted outside Inkstone. Your editor copy is preserved; use Save As or explicitly overwrite to recover it."
            } else {
                errorMessage = "\(document.displayName) changed outside Inkstone. Autosave was paused so neither version was overwritten. Reload, merge, or explicitly keep your local version."
            }
        }
    }

    private func scheduleWorkspaceIndexing() {
        guard let rootURL else { return }
        indexTask?.cancel()
        searchTask?.cancel()
        let generation = UUID()
        indexGeneration = generation
        isIndexingWorkspace = true
        let requestedRoot = rootURL.standardizedFileURL

        indexTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                // Coalesce the burst of refreshes produced by save/create operations.
                try await Task.sleep(nanoseconds: 180_000_000)
                let entries = try await workspaceIndex.buildIndex(at: requestedRoot)
                guard !Task.isCancelled,
                      self.indexGeneration == generation,
                      self.rootURL == requestedRoot else { return }
                self.indexedEntries = entries
                self.indexedDocumentCount = entries.count
                self.isIndexingWorkspace = false
                self.indexTask = nil
                self.scheduleWorkspaceSearch()
            } catch is CancellationError {
                return
            } catch {
                guard self.indexGeneration == generation, self.rootURL == requestedRoot else { return }
                self.isIndexingWorkspace = false
                self.indexTask = nil
                self.errorMessage = "Could not index \(requestedRoot.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    private func scheduleWorkspaceSearch() {
        searchTask?.cancel()
        guard rootURL != nil else {
            workspaceSearchResults = []
            return
        }
        let query = workspaceSearchQuery
        let entries = indexedEntries
        let generation = indexGeneration
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(nanoseconds: 90_000_000)
                let results = await workspaceIndex.search(query, in: entries)
                guard !Task.isCancelled, self.indexGeneration == generation,
                      self.workspaceSearchQuery == query else { return }
                self.workspaceSearchResults = results
                self.searchTask = nil
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
    }

    private func resetWorkspaceNavigation(for rootURL: URL) {
        cancelWorkspaceNavigationTasks()
        fileTree = []
        directoryContents = [:]
        loadingDirectoryPaths = []
        indexedEntries = []
        workspaceSearchResults = []
        indexedDocumentCount = 0
        workspaceSearchQuery = ""
        expandedDirectoryPaths = restoredExpansionPaths(for: rootURL)
    }

    private func cancelWorkspaceNavigationTasks() {
        rootLoadTask?.cancel()
        rootLoadTask = nil
        directoryLoadTasks.values.forEach { $0.cancel() }
        directoryLoadTasks = [:]
        indexTask?.cancel()
        indexTask = nil
        searchTask?.cancel()
        searchTask = nil
        indexGeneration = UUID()
        isLoadingWorkspaceTree = false
        isIndexingWorkspace = false
    }

    private func restoredExpansionPaths(for rootURL: URL) -> Set<String> {
        let stored = UserDefaults.standard.dictionary(forKey: Self.expansionDefaultsKey) ?? [:]
        let relativePaths = stored[rootURL.standardizedFileURL.path] as? [String] ?? []
        return Set(relativePaths.map {
            rootURL.appendingPathComponent($0, isDirectory: true).standardizedFileURL.path
        })
    }

    private func persistExpansionState() {
        guard let rootURL else { return }
        let rootPath = rootURL.standardizedFileURL.path
        var stored = UserDefaults.standard.dictionary(forKey: Self.expansionDefaultsKey) ?? [:]
        let relativePaths = expandedDirectoryPaths.compactMap { path -> String? in
            guard path.hasPrefix(rootPath + "/") else { return nil }
            return String(path.dropFirst(rootPath.count + 1))
        }
        stored[rootPath] = relativePaths.sorted()
        UserDefaults.standard.set(stored, forKey: Self.expansionDefaultsKey)
    }

    private func startAccessing(_ url: URL) {
        let standardized = url.standardizedFileURL
        guard !accessedURLs.contains(standardized) else { return }
        if standardized.startAccessingSecurityScopedResource() {
            accessedURLs.insert(standardized)
        }
    }

    private func rememberWorkspace(_ url: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: "recentWorkspaces") ?? []
        paths.removeAll { $0 == url.path }
        paths.insert(url.path, at: 0)
        UserDefaults.standard.set(Array(paths.prefix(6)), forKey: "recentWorkspaces")
        objectWillChange.send()
    }

    private var markdownContentTypes: [UTType] {
        var types: [UTType] = [.plainText]
        if let markdown = UTType(filenameExtension: "md") {
            types.insert(markdown, at: 0)
        }
        return types
    }
}
