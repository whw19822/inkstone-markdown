import Foundation
import SwiftUI

@main
struct WorkspaceRegression {
    @MainActor
    static func main() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Inkstone-WorkspaceRegression-\(UUID().uuidString)")
            .appendingPathExtension("md")
        let original = "# External file\n\nOriginal disk contents.\n"
        try original.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let suiteName = "Inkstone.WorkspaceRegression.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = EditorPreferences(defaults: defaults)
        preferences.defaultDocumentLayout = .editor
        preferences.autosaveEnabled = false
        let workspace = WorkspaceModel(
            preferences: preferences,
            documentSafety: nil,
            restoresState: false
        )
        workspace.openFromExternalEvent(url)

        guard let document = workspace.selectedDocument else {
            fatalError("External file was not opened")
        }
        precondition(document.url?.standardizedFileURL == url.standardizedFileURL)
        precondition(workspace.layout == .editor, "External file ignored the preferred Editor layout")
        precondition(workspace.columnVisibility == .all, "Editor layout unexpectedly hid the sidebar")

        preferences.defaultDocumentLayout = .preview
        preferences.readerShowsSidebar = false
        workspace.openFromExternalEvent(url)
        precondition(workspace.layout == .preview, "External file ignored the preferred Reader layout")
        precondition(workspace.columnVisibility == .detailOnly, "Reader layout did not hide its disabled sidebar")

        preferences.readerShowsSidebar = true
        workspace.openFromExternalEvent(url)
        precondition(workspace.columnVisibility == .all, "Reader layout ignored its enabled sidebar")

        preferences.defaultDocumentLayout = .editor
        workspace.openFromExternalEvent(url)

        document.text += "\nThis edit should require an explicit save.\n"
        try await Task.sleep(for: .milliseconds(900))

        precondition(document.isDirty, "Edited document did not remain dirty")
        let diskContents = try String(contentsOf: url, encoding: .utf8)
        precondition(
            diskContents == original,
            "Document was written without an explicit save"
        )

        let firstDocumentID = document.id
        workspace.newDocument()
        let secondDocumentID = workspace.selectedDocument?.id
        workspace.selectDocument(at: 0)
        precondition(
            workspace.selectedDocumentID == firstDocumentID,
            "Selecting the first tab by index failed"
        )
        workspace.selectDocument(at: 1)
        precondition(
            workspace.selectedDocumentID == secondDocumentID,
            "Selecting the second tab by index failed"
        )
        workspace.closeSelectedDocument()
        precondition(
            workspace.openDocuments.count == 1 && workspace.selectedDocumentID == firstDocumentID,
            "Closing the selected tab failed"
        )
        print("Workspace regression passed")
    }
}
