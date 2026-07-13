import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published var rootURL: URL?
    @Published var fileTree: [FileNode] = []
    @Published var openDocuments: [MarkdownDocument] = []
    @Published var selectedDocumentID: UUID?
    @Published var layout: EditorLayout = .split
    @Published var showsOutline = true
    @Published var columnVisibility: NavigationSplitViewVisibility = .all
    @Published var errorMessage: String?

    private var pdfExporter: PDFExporter?
    private var accessedURLs: Set<URL> = []
    private let supportedExtensions = Set(["md", "markdown", "mdown", "mkd", "txt"])

    var selectedDocument: MarkdownDocument? {
        guard let selectedDocumentID else { return nil }
        return openDocuments.first { $0.id == selectedDocumentID }
    }

    var recentWorkspaces: [URL] {
        let paths = UserDefaults.standard.stringArray(forKey: "recentWorkspaces") ?? []
        return paths.map(URL.init(fileURLWithPath:)).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    init() {
        if let recent = recentWorkspaces.first {
            openWorkspace(recent)
        }
    }

    deinit {
        for url in accessedURLs {
            url.stopAccessingSecurityScopedResource()
        }
    }

    func newDocument() {
        let document = MarkdownDocument(url: nil, text: "")
        openDocuments.append(document)
        selectedDocumentID = document.id
        layout = .split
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
            layout = .preview
            columnVisibility = .detailOnly
        }
    }

    func openWorkspace(_ url: URL) {
        startAccessing(url)
        rootURL = url.standardizedFileURL
        refreshFileTree()
        rememberWorkspace(url)
    }

    func openDocument(_ url: URL) {
        if let existing = openDocuments.first(where: { $0.url?.standardizedFileURL == url.standardizedFileURL }) {
            selectedDocumentID = existing.id
            return
        }

        startAccessing(url)
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let document = MarkdownDocument(url: url.standardizedFileURL, text: text)
            openDocuments.append(document)
            selectedDocumentID = document.id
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
        openDocuments.remove(at: index)
        if selectedDocumentID == document.id {
            if openDocuments.indices.contains(index) {
                selectedDocumentID = openDocuments[index].id
            } else {
                selectedDocumentID = openDocuments.last?.id
            }
        }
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
            try document.text.write(to: url, atomically: true, encoding: .utf8)
            document.markSaved()
            refreshFileTree()
            return true
        } catch {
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
            try document.text.write(to: destination, atomically: true, encoding: .utf8)
            document.markSaved(at: destination)
            refreshFileTree()
            return true
        } catch {
            errorMessage = "Could not save the document: \(error.localizedDescription)"
            return false
        }
    }

    func createFileInWorkspace(in directory: URL? = nil) {
        guard let targetDirectory = directory ?? rootURL else {
            newDocument()
            return
        }
        let baseName = "Untitled"
        var candidate = targetDirectory.appendingPathComponent(baseName).appendingPathExtension("md")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = targetDirectory.appendingPathComponent("\(baseName) \(suffix)").appendingPathExtension("md")
            suffix += 1
        }
        do {
            try "# Untitled\n\nStart writing…\n".write(to: candidate, atomically: true, encoding: .utf8)
            refreshFileTree()
            openDocument(candidate)
        } catch {
            errorMessage = "Could not create a new file: \(error.localizedDescription)"
        }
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
                    document.url = destination
                    document.displayName = destination.lastPathComponent
                } else if node.isDirectory, documentURL.path.hasPrefix(oldPath + "/") {
                    let suffix = String(documentURL.path.dropFirst(oldPath.count + 1))
                    let movedURL = destination.appendingPathComponent(suffix)
                    document.url = movedURL
                    document.displayName = movedURL.lastPathComponent
                }
            }
            refreshFileTree()
        } catch {
            errorMessage = "Could not rename \(node.name): \(error.localizedDescription)"
        }
    }

    func refreshFileTree() {
        guard let rootURL else {
            fileTree = []
            return
        }
        fileTree = loadChildren(of: rootURL)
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

    private func loadChildren(of directory: URL) -> [FileNode] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey, .nameKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        return urls.compactMap { url -> FileNode? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isHidden != true else { return nil }
            let isDirectory = values.isDirectory == true
            if isDirectory {
                return FileNode(url: url, isDirectory: true, children: loadChildren(of: url))
            }
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            return FileNode(url: url, isDirectory: false, children: nil)
        }
        .sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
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
