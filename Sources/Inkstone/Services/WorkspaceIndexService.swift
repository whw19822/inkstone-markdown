import Foundation

struct WorkspaceDirectoryEntry: Sendable, Equatable {
    let url: URL
    let isDirectory: Bool
}

struct WorkspaceIndexEntry: Identifiable, Sendable, Equatable {
    var id: String { url.path }

    let url: URL
    let relativePath: String
    let content: String?

    var name: String { url.lastPathComponent }
}

struct WorkspaceSearchResult: Identifiable, Sendable, Equatable {
    var id: String { entry.id }

    let entry: WorkspaceIndexEntry
    let contentPreview: String?

    var url: URL { entry.url }
    var name: String { entry.name }
    var relativePath: String { entry.relativePath }
}

/// Performs all filesystem traversal and content reads away from the main actor.
/// Directory browsing and recursive content indexing deliberately use separate APIs:
/// the sidebar can reveal one folder immediately without waiting for a whole workspace.
struct WorkspaceIndexService: Sendable {
    static let supportedExtensions = Set(["md", "markdown", "mdown", "mkd", "txt"])
    static let ignoredDirectoryNames = Set([
        ".git", ".hg", ".svn", ".build", ".swiftpm", ".idea", ".vscode",
        "node_modules", "build", "DerivedData", "Pods", "Carthage", "vendor"
    ])

    private static let maximumIndexedFileSize = 1_048_576

    func entries(in directory: URL) async throws -> [WorkspaceDirectoryEntry] {
        let task = Task.detached(priority: .userInitiated) {
            try Self.readDirectory(directory)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func buildIndex(at rootURL: URL) async throws -> [WorkspaceIndexEntry] {
        let task = Task.detached(priority: .utility) {
            try Self.readIndex(rootURL)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func search(
        _ query: String,
        in entries: [WorkspaceIndexEntry],
        limit: Int = 200
    ) async -> [WorkspaceSearchResult] {
        let task = Task.detached(priority: .userInitiated) {
            Self.searchSynchronously(query, in: entries, limit: limit)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func readDirectory(_ directory: URL) throws -> [WorkspaceDirectoryEntry] {
        try Task.checkCancellation()
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isHiddenKey, .isPackageKey, .isSymbolicLinkKey
        ]
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )

        return try urls.compactMap { url in
            try Task.checkCancellation()
            let values = try url.resourceValues(forKeys: keys)
            guard values.isHidden != true, values.isSymbolicLink != true else { return nil }
            if values.isDirectory == true {
                guard values.isPackage != true, !isIgnoredDirectory(url.lastPathComponent) else { return nil }
                return WorkspaceDirectoryEntry(url: url.standardizedFileURL, isDirectory: true)
            }
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { return nil }
            return WorkspaceDirectoryEntry(url: url.standardizedFileURL, isDirectory: false)
        }
        .sorted(by: sortDirectoryEntries)
    }

    private static func readIndex(_ rootURL: URL) throws -> [WorkspaceIndexEntry] {
        try Task.checkCancellation()
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isHiddenKey, .isPackageKey, .isRegularFileKey,
            .isSymbolicLinkKey, .fileSizeKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }

        var entries: [WorkspaceIndexEntry] = []
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys), values.isHidden != true else {
                continue
            }
            if values.isDirectory == true {
                if values.isPackage == true || values.isSymbolicLink == true || isIgnoredDirectory(url.lastPathComponent) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  supportedExtensions.contains(url.pathExtension.lowercased()) else { continue }

            let standardizedURL = url.standardizedFileURL
            let relativePath = relativePath(for: standardizedURL, rootURL: rootURL)
            let content: String?
            if (values.fileSize ?? 0) <= maximumIndexedFileSize {
                content = try? String(contentsOf: standardizedURL, encoding: .utf8)
            } else {
                content = nil
            }
            entries.append(
                WorkspaceIndexEntry(
                    url: standardizedURL,
                    relativePath: relativePath,
                    content: content
                )
            )
        }

        return entries.sorted {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }
    }

    private static func searchSynchronously(
        _ query: String,
        in entries: [WorkspaceIndexEntry],
        limit: Int
    ) -> [WorkspaceSearchResult] {
        let terms = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current) }

        if terms.isEmpty {
            return entries.prefix(limit).map { WorkspaceSearchResult(entry: $0, contentPreview: nil) }
        }

        var matches: [(score: Int, result: WorkspaceSearchResult)] = []
        matches.reserveCapacity(min(entries.count, limit))
        for entry in entries {
            guard !Task.isCancelled else { return [] }
            let name = entry.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let path = entry.relativePath.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let content = entry.content?.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            guard terms.allSatisfy({ path.contains($0) || content?.contains($0) == true }) else { continue }

            let filenameMatchesAll = terms.allSatisfy { name.contains($0) }
            let pathMatchesAll = terms.allSatisfy { path.contains($0) }
            let score: Int
            if name == terms.joined(separator: " ") || name == terms.joined(separator: " ") + ".md" {
                score = 0
            } else if filenameMatchesAll {
                score = 1
            } else if pathMatchesAll {
                score = 2
            } else {
                score = 3
            }

            let preview = filenameMatchesAll || pathMatchesAll
                ? nil
                : contentPreview(in: entry.content, matching: terms.first ?? "")
            matches.append((score, WorkspaceSearchResult(entry: entry, contentPreview: preview)))
        }

        return matches
            .sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                return $0.result.relativePath.localizedStandardCompare($1.result.relativePath) == .orderedAscending
            }
            .prefix(limit)
            .map(\.result)
    }

    private static func contentPreview(in content: String?, matching term: String) -> String? {
        guard let content, !content.isEmpty else { return nil }
        let lines = content.split(whereSeparator: \.isNewline)
        let matchingLine = lines.first {
            String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(term)
        }
        let line = String(matchingLine ?? lines.first ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        return line.count > 140 ? String(line.prefix(137)) + "…" : line
    }

    private static func relativePath(for url: URL, rootURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let path = url.path
        guard path.hasPrefix(rootPath + "/") else { return url.lastPathComponent }
        return String(path.dropFirst(rootPath.count + 1))
    }

    private static func isIgnoredDirectory(_ name: String) -> Bool {
        ignoredDirectoryNames.contains(name)
    }

    private static func sortDirectoryEntries(
        _ lhs: WorkspaceDirectoryEntry,
        _ rhs: WorkspaceDirectoryEntry
    ) -> Bool {
        if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
        return lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent) == .orderedAscending
    }
}
