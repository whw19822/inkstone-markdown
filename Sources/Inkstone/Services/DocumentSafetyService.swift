import AppKit
import Foundation

struct DocumentRecoveryRecord: Codable {
    let id: UUID
    let url: URL?
    let securityScopedBookmark: Data?
    let displayName: String
    let text: String
    let savedText: String
    let updatedAt: Date
}

struct WorkspaceSessionRecord: Codable {
    let version: Int
    let documentIDs: [UUID]
    let selectedDocumentID: UUID?
    let rootURL: URL?
    let rootSecurityScopedBookmark: Data?
    let layout: String
    let showsOutline: Bool
    let updatedAt: Date

    static let currentVersion = 1
}

/// Owns recovery persistence, coordinated file I/O, and external file presenters.
///
/// The service deliberately stores recovery data outside the edited workspace so a
/// partially written workspace file can never destroy the only recoverable copy.
final class DocumentSafetyService {
    enum ConditionalWriteResult {
        case written
        case changedOnDisk(String)
        case missing
    }

    enum SafetyError: LocalizedError {
        case couldNotCreateStorage(Error)
        case missingCoordinatedResult(URL)

        var errorDescription: String? {
            switch self {
            case .couldNotCreateStorage(let error):
                "Could not prepare document recovery storage: \(error.localizedDescription)"
            case .missingCoordinatedResult(let url):
                "The coordinated file operation did not complete for \(url.lastPathComponent)."
            }
        }
    }

    private let fileManager: FileManager
    private let recoveryURL: URL
    private let sessionURL: URL
    private var presenters: [UUID: DocumentFilePresenter] = [:]

    init(fileManager: FileManager = .default, storageURL: URL? = nil) throws {
        self.fileManager = fileManager
        let baseURL: URL
        if let storageURL {
            baseURL = storageURL
        } else {
            baseURL = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("Inkstone", isDirectory: true)
        }
        self.recoveryURL = baseURL.appendingPathComponent("Recovery", isDirectory: true)
        self.sessionURL = baseURL.appendingPathComponent("OpenSession.json")

        do {
            try fileManager.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        } catch {
            throw SafetyError.couldNotCreateStorage(error)
        }
    }

    deinit {
        presenters.values.forEach(NSFileCoordinator.removeFilePresenter)
    }

    func persistRecovery(_ record: DocumentRecoveryRecord) throws {
        try atomicEncode(record, to: recoveryFileURL(for: record.id))
    }

    func removeRecovery(for id: UUID) {
        try? fileManager.removeItem(at: recoveryFileURL(for: id))
    }

    func recoveryRecord(for id: UUID) -> DocumentRecoveryRecord? {
        decode(DocumentRecoveryRecord.self, from: recoveryFileURL(for: id))
    }

    func persistSession(_ session: WorkspaceSessionRecord) throws {
        try atomicEncode(session, to: sessionURL)
    }

    func loadSession() -> WorkspaceSessionRecord? {
        decode(WorkspaceSessionRecord.self, from: sessionURL)
    }

    func securityScopedBookmark(for url: URL?) -> Data? {
        guard let url else { return nil }
        return try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    func resolveURL(_ fallbackURL: URL?, bookmark: Data?) -> URL? {
        guard let bookmark else { return fallbackURL?.standardizedFileURL }
        var isStale = false
        if let resolved = try? URL(
            resolvingBookmarkData: bookmark,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            return resolved.standardizedFileURL
        }
        return fallbackURL?.standardizedFileURL
    }

    func readText(from url: URL) throws -> String {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<String, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result {
                try String(contentsOf: coordinatedURL, encoding: .utf8)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw SafetyError.missingCoordinatedResult(url) }
        return try result.get()
    }

    /// Uses file coordination plus an atomic replacement. This ensures readers see
    /// either the complete old revision or the complete new revision.
    func writeText(_ text: String, to url: URL) throws {
        let data = Data(text.utf8)
        guard fileManager.fileExists(atPath: url.path) else {
            // There is no existing revision to coordinate with. Atomic creation
            // still prevents a partial file from becoming visible.
            try data.write(to: url, options: .atomic)
            return
        }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            result = Result {
                try data.write(to: coordinatedURL, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw SafetyError.missingCoordinatedResult(url) }
        try result.get()
    }

    /// Performs the optimistic-lock check and replacement inside one coordinated
    /// write claim, closing the race between checking the disk and replacing it.
    func writeText(
        _ text: String,
        to url: URL,
        replacingExpectedText expectedText: String
    ) throws -> ConditionalWriteResult {
        let data = Data(text.utf8)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<ConditionalWriteResult, Error>?
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { coordinatedURL in
            result = Result {
                guard self.fileManager.fileExists(atPath: coordinatedURL.path) else {
                    return .missing
                }
                let diskText = try String(contentsOf: coordinatedURL, encoding: .utf8)
                guard diskText == expectedText else {
                    return .changedOnDisk(diskText)
                }
                try data.write(to: coordinatedURL, options: .atomic)
                return .written
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw SafetyError.missingCoordinatedResult(url) }
        return try result.get()
    }

    @discardableResult
    func monitor(
        documentID: UUID,
        at url: URL,
        changeHandler: @escaping (DocumentFilePresenter.Event) -> Void
    ) -> UUID {
        stopMonitoring(documentID: documentID)
        let presenter = DocumentFilePresenter(url: url, changeHandler: changeHandler)
        presenters[documentID] = presenter
        NSFileCoordinator.addFilePresenter(presenter)
        return documentID
    }

    func stopMonitoring(documentID: UUID) {
        guard let presenter = presenters.removeValue(forKey: documentID) else { return }
        NSFileCoordinator.removeFilePresenter(presenter)
    }

    private func recoveryFileURL(for id: UUID) -> URL {
        recoveryURL.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private func atomicEncode<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }
}

final class DocumentFilePresenter: NSObject, NSFilePresenter {
    enum Event {
        case changed
        case moved(URL)
        case deleted
    }

    private(set) var presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let changeHandler: (Event) -> Void

    init(url: URL, changeHandler: @escaping (Event) -> Void) {
        self.presentedItemURL = url
        self.changeHandler = changeHandler
        let queue = OperationQueue()
        queue.name = "com.inkstone.file-presenter.\(UUID().uuidString)"
        queue.maxConcurrentOperationCount = 1
        self.presentedItemOperationQueue = queue
        super.init()
    }

    func presentedItemDidChange() {
        changeHandler(.changed)
    }

    func presentedItemDidMove(to newURL: URL) {
        presentedItemURL = newURL
        changeHandler(.moved(newURL))
    }

    func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) {
        changeHandler(.deleted)
        completionHandler(nil)
    }
}
