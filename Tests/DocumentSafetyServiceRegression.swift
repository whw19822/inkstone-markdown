import Foundation

@main
enum DocumentSafetyServiceRegression {
    static func main() throws {
        let fileManager = FileManager.default
        let sandbox = fileManager.temporaryDirectory
            .appendingPathComponent("InkstoneDocumentSafety-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: sandbox) }

        let storeURL = sandbox.appendingPathComponent("Store", isDirectory: true)
        let workspaceURL = sandbox.appendingPathComponent("Workspace", isDirectory: true)
        try fileManager.createDirectory(at: workspaceURL, withIntermediateDirectories: true)
        let documentURL = workspaceURL.appendingPathComponent("note.md")
        let service = try DocumentSafetyService(fileManager: fileManager, storageURL: storeURL)

        try service.writeText("one", to: documentURL)
        try expect(fileManager.fileExists(atPath: documentURL.path), "atomic create produced target")
        let directCreatedText = try String(contentsOf: documentURL, encoding: .utf8)
        try expect(directCreatedText == "one", "direct read after atomic create")
        let createdText: String
        do {
            createdText = try service.readText(from: documentURL)
        } catch {
            let nsError = error as NSError
            throw RegressionFailure("coordinated read failed: \(nsError), \(nsError.userInfo)")
        }
        try expect(createdText == "one", "coordinated create/read")

        let firstWrite = try service.writeText("two", to: documentURL, replacingExpectedText: "one")
        if case .written = firstWrite {} else {
            throw RegressionFailure("expected conditional write to succeed")
        }

        try Data("external".utf8).write(to: documentURL, options: .atomic)
        let conflictedWrite = try service.writeText("local", to: documentURL, replacingExpectedText: "two")
        if case .changedOnDisk(let diskText) = conflictedWrite {
            try expect(diskText == "external", "conflict returns external content")
        } else {
            throw RegressionFailure("expected external change to block replacement")
        }
        let textAfterConflict = try service.readText(from: documentURL)
        try expect(textAfterConflict == "external", "conflict leaves disk untouched")

        let documentID = UUID()
        let recovery = DocumentRecoveryRecord(
            id: documentID,
            url: documentURL,
            securityScopedBookmark: nil,
            displayName: "note.md",
            text: "local draft",
            savedText: "two",
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try service.persistRecovery(recovery)
        let restoredRecovery = try require(service.recoveryRecord(for: documentID), "recovery round trip")
        try expect(restoredRecovery.text == "local draft", "recovery retains local draft")
        try expect(restoredRecovery.savedText == "two", "recovery retains comparison baseline")

        let session = WorkspaceSessionRecord(
            version: WorkspaceSessionRecord.currentVersion,
            documentIDs: [documentID],
            selectedDocumentID: documentID,
            rootURL: workspaceURL,
            rootSecurityScopedBookmark: nil,
            layout: "split",
            showsOutline: true,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_001)
        )
        try service.persistSession(session)
        let restoredSession = try require(service.loadSession(), "session round trip")
        try expect(restoredSession.documentIDs == [documentID], "session retains tab order")
        try expect(restoredSession.selectedDocumentID == documentID, "session retains selection")

        try fileManager.removeItem(at: documentURL)
        let missingWrite = try service.writeText("local", to: documentURL, replacingExpectedText: "external")
        if case .missing = missingWrite {} else {
            throw RegressionFailure("expected a deleted file to block conditional replacement")
        }

        print("DocumentSafetyService regression passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ label: String) throws {
        guard condition() else { throw RegressionFailure("failed: \(label)") }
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
