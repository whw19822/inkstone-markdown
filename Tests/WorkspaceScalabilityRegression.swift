import Foundation
import SwiftUI

@main
enum WorkspaceScalabilityRegression {
    @MainActor
    static func main() async throws {
        let defaults = UserDefaults.standard
        let previousRecents = defaults.stringArray(forKey: "recentWorkspaces")
        let previousExpansion = defaults.dictionary(forKey: "workspaceExpandedDirectories")
        defer {
            if let previousRecents {
                defaults.set(previousRecents, forKey: "recentWorkspaces")
            } else {
                defaults.removeObject(forKey: "recentWorkspaces")
            }
            if let previousExpansion {
                defaults.set(previousExpansion, forKey: "workspaceExpandedDirectories")
            } else {
                defaults.removeObject(forKey: "workspaceExpandedDirectories")
            }
        }

        try await indexSearchAndIgnoreRules()
        try await lazyLoadingAndExpansionPersistence()
        try await launchAndAutosavePreferences()
        print("Workspace scalability regression passed")
    }

    private static func indexSearchAndIgnoreRules() async throws {
        try await withSandbox(named: "Index") { sandbox in
            let root = sandbox.appendingPathComponent("Workspace", isDirectory: true)
            let guides = root.appendingPathComponent("Guides/Deep", isDirectory: true)
            let ignored = root.appendingPathComponent("node_modules/package", isDirectory: true)
            let hidden = root.appendingPathComponent(".git", isDirectory: true)
            try FileManager.default.createDirectory(at: guides, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: ignored, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
            try "# Readme\n\nWorkspace overview".write(
                to: root.appendingPathComponent("README.md"), atomically: true, encoding: .utf8
            )
            try "# Search\n\nA uniquely searchable phrase: lunar basalt.".write(
                to: guides.appendingPathComponent("field-notes.markdown"), atomically: true, encoding: .utf8
            )
            try "not Markdown".write(
                to: root.appendingPathComponent("image.json"), atomically: true, encoding: .utf8
            )
            try "secret".write(
                to: ignored.appendingPathComponent("secret.md"), atomically: true, encoding: .utf8
            )
            try "internal".write(
                to: hidden.appendingPathComponent("internal.md"), atomically: true, encoding: .utf8
            )

            let service = WorkspaceIndexService()
            let rootEntries = try await service.entries(in: root)
            try expect(
                rootEntries.map { $0.url.lastPathComponent } == ["Guides", "README.md"],
                "root listing is shallow, sorted, and filters unsupported or ignored items"
            )

            let index = try await service.buildIndex(at: root)
            try expect(index.count == 2, "recursive index contains only supported workspace documents")
            try expect(
                !index.contains(where: { $0.relativePath.contains("node_modules") || $0.relativePath.contains(".git") }),
                "recursive index skips ignored dependency and metadata folders"
            )

            let filenameResults = await service.search("field notes", in: index)
            try expect(
                filenameResults.first?.name == "field-notes.markdown",
                "filename search ranks the matching document"
            )
            let contentResults = await service.search("lunar basalt", in: index)
            try expect(
                contentResults.first?.name == "field-notes.markdown",
                "content search finds words inside Markdown documents"
            )
            try expect(
                contentResults.first?.contentPreview?.contains("lunar basalt") == true,
                "content search returns a useful matching-line preview"
            )
        }
    }

    @MainActor
    private static func lazyLoadingAndExpansionPersistence() async throws {
        try await withSandbox(named: "LazyTree") { sandbox in
            let root = sandbox.appendingPathComponent("Workspace", isDirectory: true)
            let section = root.appendingPathComponent("Section", isDirectory: true)
            let deep = section.appendingPathComponent("Deep", isDirectory: true)
            try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
            try "deep content".write(
                to: deep.appendingPathComponent("note.md"), atomically: true, encoding: .utf8
            )
            let safety = try DocumentSafetyService(
                storageURL: sandbox.appendingPathComponent("Store", isDirectory: true)
            )
            let workspace = WorkspaceModel(documentSafety: safety, restoresState: false)
            workspace.openWorkspace(root)
            try await waitUntil("root directory loads") { !workspace.isLoadingWorkspaceTree }

            let sectionNode = try require(
                workspace.fileTree.first(where: { $0.name == "Section" }),
                "shallow root directory node"
            )
            try expect(workspace.directoryContents.isEmpty, "opening a workspace does not recursively load folders")

            workspace.setDirectoryExpanded(sectionNode.url, isExpanded: true)
            try await waitUntil("expanded directory loads") { !workspace.isLoadingDirectory(sectionNode.url) }
            let sectionChildren = workspace.children(of: sectionNode.url)
            let deepNode = try require(sectionChildren.first(where: { $0.name == "Deep" }), "deep directory node")
            try expect(
                workspace.children(of: deepNode.url).isEmpty,
                "revealing a folder does not pre-load its descendants"
            )
            workspace.setDirectoryExpanded(deepNode.url, isExpanded: true)
            try await waitUntil("deep directory loads") { !workspace.isLoadingDirectory(deepNode.url) }
            try expect(
                workspace.children(of: deepNode.url).map(\.name) == ["note.md"],
                "nested folder loads only when expanded"
            )

            let reopened = WorkspaceModel(documentSafety: safety, restoresState: false)
            reopened.openWorkspace(root)
            try expect(reopened.isDirectoryExpanded(sectionNode.url), "workspace remembers top-level expansion")
            try expect(reopened.isDirectoryExpanded(deepNode.url), "workspace remembers nested expansion")

            try await waitUntil("workspace index completes") { !workspace.isIndexingWorkspace }
            workspace.workspaceSearchQuery = "deep content"
            try await waitUntil("model content search completes") {
                workspace.workspaceSearchResults.first?.name == "note.md"
            }
        }
    }

    @MainActor
    private static func launchAndAutosavePreferences() async throws {
        try await withSandbox(named: "Preferences") { sandbox in
            let suiteName = "Inkstone.WorkspaceScalability.\(UUID().uuidString)"
            guard let preferenceDefaults = UserDefaults(suiteName: suiteName) else {
                throw RegressionFailure("failed: create isolated preference defaults")
            }
            defer { preferenceDefaults.removePersistentDomain(forName: suiteName) }

            let root = sandbox.appendingPathComponent("Workspace", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let noteURL = root.appendingPathComponent("autosave.md")
            try "original".write(to: noteURL, atomically: true, encoding: .utf8)
            let store = sandbox.appendingPathComponent("Store", isDirectory: true)

            preferenceDefaults.set(AppLaunchBehavior.showWelcome.rawValue, forKey: "launchBehavior")
            preferenceDefaults.set(false, forKey: "autosaveEnabled")
            preferenceDefaults.set(0.5, forKey: "autosaveDelay")
            let preferences = EditorPreferences(defaults: preferenceDefaults)
            let safety = try DocumentSafetyService(storageURL: store)
            let workspace = WorkspaceModel(
                preferences: preferences,
                documentSafety: safety,
                restoresState: true
            )
            try expect(workspace.rootURL == nil, "Show Welcome launch behavior starts clean")

            workspace.openWorkspace(root)
            do {
                _ = try safety.readText(from: noteURL)
            } catch {
                throw RegressionFailure("direct coordinated read failed: \(error as NSError)")
            }
            workspace.openDocument(noteURL)
            let document = try require(
                workspace.selectedDocument,
                "autosave test document; \(workspace.errorMessage ?? "no model error")"
            )
            document.text = "recovery only"
            try await Task.sleep(nanoseconds: 700_000_000)
            try expect(
                try String(contentsOf: noteURL, encoding: .utf8) == "original",
                "disabled disk autosave leaves the file unchanged"
            )
            try expect(
                safety.recoveryRecord(for: document.id)?.text == "recovery only",
                "disabled disk autosave still persists a recovery snapshot"
            )

            preferences.autosaveEnabled = true
            document.text = "disk autosave enabled"
            try await Task.sleep(nanoseconds: 850_000_000)
            try expect(
                try String(contentsOf: noteURL, encoding: .utf8) == "disk autosave enabled",
                "enabled disk autosave uses the configured delay"
            )

            preferenceDefaults.set(AppLaunchBehavior.restoreLastSession.rawValue, forKey: "launchBehavior")
            let restorePreferences = EditorPreferences(defaults: preferenceDefaults)
            let restoredWorkspace = WorkspaceModel(
                preferences: restorePreferences,
                documentSafety: try DocumentSafetyService(storageURL: store),
                restoresState: true
            )
            try expect(
                restoredWorkspace.openDocuments.contains(where: { $0.url?.standardizedFileURL == noteURL.standardizedFileURL }),
                "Restore Last Session reopens document tabs"
            )

            preferenceDefaults.set(AppLaunchBehavior.openRecentWorkspace.rawValue, forKey: "launchBehavior")
            let recentPreferences = EditorPreferences(defaults: preferenceDefaults)
            let recentWorkspace = WorkspaceModel(
                preferences: recentPreferences,
                documentSafety: try DocumentSafetyService(storageURL: store),
                restoresState: true
            )
            try expect(
                recentWorkspace.rootURL?.standardizedFileURL == root.standardizedFileURL,
                "Open Recent Workspace launch behavior opens the folder"
            )
            try expect(recentWorkspace.openDocuments.isEmpty, "Open Recent Workspace does not restore tabs")
        }
    }

    private static func waitUntil(
        _ label: String,
        timeoutNanoseconds: UInt64 = 3_000_000_000,
        condition: @MainActor @Sendable @escaping () -> Bool
    ) async throws {
        let start = ContinuousClock.now
        while !(await MainActor.run(body: condition)) {
            if ContinuousClock.now - start > .nanoseconds(Int64(timeoutNanoseconds)) {
                throw RegressionFailure("timed out: \(label)")
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
    }

    private static func withSandbox(
        named name: String,
        _ body: (URL) async throws -> Void
    ) async throws {
        let sandbox = FileManager.default.temporaryDirectory
            .appendingPathComponent("Inkstone-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        try await body(sandbox)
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
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
