import Foundation
import SwiftUI

@main
struct WorkspaceRegression {
    @MainActor
    static func main() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Inkstone-WorkspaceRegression-\(UUID().uuidString)")
            .appendingPathExtension("md")
        let original = "# 阅读模式\n\n磁盘原始内容。\n"
        try original.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let workspace = WorkspaceModel()
        workspace.openFromExternalEvent(url)

        guard let document = workspace.selectedDocument else {
            fatalError("External file was not opened")
        }
        precondition(document.url?.standardizedFileURL == url.standardizedFileURL)
        precondition(workspace.layout == .live, "External file did not enter Live Editor mode")
        precondition(workspace.columnVisibility == .detailOnly, "Sidebar remained visible")

        let firstDocumentID = document.id
        workspace.openFromExternalEvent(url)
        precondition(
            workspace.openDocuments.count == 1 && workspace.selectedDocumentID == firstDocumentID,
            "Opening the same external file twice created a duplicate document"
        )

        document.text += "\n这次编辑只能手动保存。\n"
        try await Task.sleep(for: .milliseconds(900))

        precondition(document.isDirty, "Edited document did not remain dirty")
        let diskContents = try String(contentsOf: url, encoding: .utf8)
        precondition(
            diskContents == original,
            "Document was written without an explicit save"
        )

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
