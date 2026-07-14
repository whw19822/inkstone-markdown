import Foundation
import SwiftUI

@main
enum NewDocumentPersistenceRegression {
    @MainActor
    static func main() async throws {
        let defaults = UserDefaults.standard
        let previousRecents = defaults.stringArray(forKey: "recentWorkspaces")
        defer {
            if let previousRecents {
                defaults.set(previousRecents, forKey: "recentWorkspaces")
            } else {
                defaults.removeObject(forKey: "recentWorkspaces")
            }
        }

        try workspaceCreationUsesRealEmptyFiles()
        try noWorkspaceUsesRecoveryBackedUntitledDraft()
        try workspaceCreationFailureDoesNotCreateUntitledDraft()
        try sessionRestoresWorkspaceBackedNewDocument()
        print("New document persistence regression passed")
    }

    @MainActor
    private static func workspaceCreationUsesRealEmptyFiles() throws {
        try withSandbox(named: "WorkspaceCreation") { sandbox in
            let workspaceURL = sandbox.appendingPathComponent("Workspace", isDirectory: true)
            let storeURL = sandbox.appendingPathComponent("Store", isDirectory: true)
            try FileManager.default.createDirectory(at: workspaceURL, withIntermediateDirectories: true)

            let firstCollision = workspaceURL.appendingPathComponent("Untitled.md")
            let secondCollision = workspaceURL.appendingPathComponent("Untitled 2.md")
            try "keep one".write(to: firstCollision, atomically: true, encoding: .utf8)
            try "keep two".write(to: secondCollision, atomically: true, encoding: .utf8)

            let safety = try DocumentSafetyService(storageURL: storeURL)
            let workspace = WorkspaceModel(documentSafety: safety, restoresState: false)
            workspace.openWorkspace(workspaceURL)
            workspace.newDocument()

            let firstNewDocument = try require(
                workspace.selectedDocument,
                "workspace New Document selection; \(workspace.errorMessage ?? "no model error")"
            )
            let expectedFirstURL = workspaceURL.appendingPathComponent("Untitled 3.md")
            try expect(
                firstNewDocument.url?.standardizedFileURL == expectedFirstURL.standardizedFileURL,
                "New Document chooses the next unique workspace path"
            )
            try expect(!firstNewDocument.isDirty, "new workspace file starts clean")
            try expect(
                try String(contentsOf: expectedFirstURL, encoding: .utf8).isEmpty,
                "new workspace file starts empty"
            )
            try expect(
                try String(contentsOf: firstCollision, encoding: .utf8) == "keep one"
                    && String(contentsOf: secondCollision, encoding: .utf8) == "keep two",
                "unique naming does not replace existing files"
            )

            try expect(
                firstNewDocument.url != nil,
                "workspace documents already have a path, so Save does not invoke Save As"
            )

            try expect(workspace.createFileInWorkspace(), "explicit workspace creation succeeds")
            let secondNewDocument = try require(workspace.selectedDocument, "explicit workspace file selection")
            let expectedSecondURL = workspaceURL.appendingPathComponent("Untitled 4.md")
            try expect(
                secondNewDocument.url?.standardizedFileURL == expectedSecondURL.standardizedFileURL,
                "all workspace creation commands share unique naming"
            )
            try expect(
                try String(contentsOf: expectedSecondURL, encoding: .utf8).isEmpty,
                "all workspace creation commands share empty initial content"
            )
            try expect(
                workspace.openDocuments.allSatisfy { $0.url != nil },
                "normal workspace creation never adds a pathless draft"
            )

            workspace.newUntitledDocument()
            let intentionalDraft = try require(workspace.selectedDocument, "intentional untitled selection")
            try expect(intentionalDraft.url == nil, "explicit untitled API remains pathless")
            try expect(
                safety.recoveryRecord(for: intentionalDraft.id) != nil,
                "explicit untitled API immediately persists a recovery record"
            )
        }
    }

    @MainActor
    private static func noWorkspaceUsesRecoveryBackedUntitledDraft() throws {
        try withSandbox(named: "NoWorkspace") { sandbox in
            let safety = try DocumentSafetyService(
                storageURL: sandbox.appendingPathComponent("Store", isDirectory: true)
            )
            let workspace = WorkspaceModel(documentSafety: safety, restoresState: false)
            workspace.newDocument()

            let draft = try require(workspace.selectedDocument, "no-workspace draft selection")
            try expect(draft.url == nil, "New Document without a workspace stays untitled")
            try expect(
                safety.recoveryRecord(for: draft.id) != nil,
                "no-workspace draft is recovery-backed immediately"
            )
        }
    }

    @MainActor
    private static func workspaceCreationFailureDoesNotCreateUntitledDraft() throws {
        try withSandbox(named: "CreationFailure") { sandbox in
            let missingWorkspace = sandbox.appendingPathComponent("Missing", isDirectory: true)
            let safety = try DocumentSafetyService(
                storageURL: sandbox.appendingPathComponent("Store", isDirectory: true)
            )
            let workspace = WorkspaceModel(documentSafety: safety, restoresState: false)
            workspace.openWorkspace(missingWorkspace)
            workspace.newDocument()

            try expect(workspace.openDocuments.isEmpty, "failed workspace creation adds no document")
            try expect(workspace.selectedDocument == nil, "failed workspace creation changes no selection")
            try expect(
                workspace.errorMessage?.contains("not an available folder") == true,
                "failed workspace creation explains the unavailable destination"
            )
        }
    }

    @MainActor
    private static func sessionRestoresWorkspaceBackedNewDocument() throws {
        try withSandbox(named: "SessionRestore") { sandbox in
            let workspaceURL = sandbox.appendingPathComponent("Workspace", isDirectory: true)
            let storeURL = sandbox.appendingPathComponent("Store", isDirectory: true)
            try FileManager.default.createDirectory(at: workspaceURL, withIntermediateDirectories: true)
            let safety = try DocumentSafetyService(storageURL: storeURL)

            var firstWorkspace: WorkspaceModel? = WorkspaceModel(
                documentSafety: safety,
                restoresState: false
            )
            firstWorkspace?.openWorkspace(workspaceURL)
            firstWorkspace?.newDocument()
            let original = try require(firstWorkspace?.selectedDocument, "original session document")
            let originalID = original.id
            let originalURL = try require(original.url, "original session document path")
            firstWorkspace = nil

            // A fresh service mirrors an app relaunch and starts with no live file presenters.
            let restoredSafety = try DocumentSafetyService(storageURL: storeURL)
            let restoredWorkspace = WorkspaceModel(documentSafety: restoredSafety, restoresState: true)
            let restored = try require(restoredWorkspace.selectedDocument, "restored session document")
            try expect(restored.id == originalID, "session keeps the new document identity")
            try expect(
                restored.url?.standardizedFileURL == originalURL.standardizedFileURL,
                "session restores the new document as a workspace-backed file"
            )
            try expect(restored.text.isEmpty, "session restores the new empty workspace document")
        }
    }

    private static func withSandbox(
        named name: String,
        _ body: (URL) throws -> Void
    ) throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("Inkstone-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        try body(sandbox)
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
        guard try condition() else { throw RegressionFailure("failed: \(label)") }
    }

    private static func require<T>(_ value: T?, _ label: String) throws -> T {
        guard let value else { throw RegressionFailure("failed: \(label)") }
        return value
    }
}

private struct RegressionFailure: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
