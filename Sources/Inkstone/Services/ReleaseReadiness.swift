import Foundation

struct AppReleaseInfo: Equatable, Sendable {
    let version: String
    let build: Int
    let bundleIdentifier: String
    let minimumSystemVersion: String?

    static func current(bundle: Bundle = .main) -> AppReleaseInfo {
        let info = bundle.infoDictionary ?? [:]
        return AppReleaseInfo(
            version: info["CFBundleShortVersionString"] as? String ?? "Development",
            build: Int(info["CFBundleVersion"] as? String ?? "0") ?? 0,
            bundleIdentifier: bundle.bundleIdentifier ?? "unknown",
            minimumSystemVersion: info["LSMinimumSystemVersion"] as? String
        )
    }
}
struct ReleaseArtifact: Codable, Equatable, Sendable {
    let fileName: String
    let sha256: String
    let byteCount: Int
    let architecture: String
    let downloadURL: URL?

    init(
        fileName: String,
        sha256: String,
        byteCount: Int,
        architecture: String,
        downloadURL: URL? = nil
    ) {
        self.fileName = fileName
        self.sha256 = sha256
        self.byteCount = byteCount
        self.architecture = architecture
        self.downloadURL = downloadURL
    }
}

struct ReleaseManifest: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let version: String
    let build: Int
    let minimumSystemVersion: String
    let publishedAt: String
    let artifact: ReleaseArtifact
    let releaseNotesURL: URL?

    init(
        schemaVersion: Int,
        version: String,
        build: Int,
        minimumSystemVersion: String,
        publishedAt: String,
        artifact: ReleaseArtifact,
        releaseNotesURL: URL? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.build = build
        self.minimumSystemVersion = minimumSystemVersion
        self.publishedAt = publishedAt
        self.artifact = artifact
        self.releaseNotesURL = releaseNotesURL
    }
}

enum UpdateReadiness: Equatable, Sendable {
    case upToDate
    case updateAvailable(ReleaseManifest)
    case requiresNewerSystem(ReleaseManifest)
    case invalidManifest(String)

    static func evaluate(
        _ manifest: ReleaseManifest,
        current: AppReleaseInfo = .current(),
        systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> UpdateReadiness {
        guard manifest.schemaVersion == 1 else {
            return .invalidManifest("Unsupported manifest schema version.")
        }
        guard isValidSHA256(manifest.artifact.sha256) else {
            return .invalidManifest("The artifact SHA-256 is missing or malformed.")
        }
        guard let releaseVersion = NumericVersion(manifest.version),
              let currentVersion = NumericVersion(current.version),
              let minimumSystemVersion = NumericVersion(manifest.minimumSystemVersion) else {
            return .invalidManifest("Versions must contain only numeric dot-separated components.")
        }

        let installedSystem = NumericVersion(systemVersion)
        if installedSystem < minimumSystemVersion {
            return .requiresNewerSystem(manifest)
        }
        if releaseVersion > currentVersion
            || (releaseVersion == currentVersion && manifest.build > current.build) {
            return .updateAvailable(manifest)
        }
        return .upToDate
    }

    private static func isValidSHA256(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { $0.isHexDigit }
    }
}

private struct NumericVersion: Comparable {
    let components: [Int]

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              parts.compactMap({ Int($0) }).count == parts.count else {
            return nil
        }
        components = parts.map { Int($0)! }
    }

    init(_ version: OperatingSystemVersion) {
        components = [version.majorVersion, version.minorVersion, version.patchVersion]
    }

    static func < (lhs: NumericVersion, rhs: NumericVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

enum DiagnosticsReport {
    static func make(bundle: Bundle = .main, processInfo: ProcessInfo = .processInfo) -> String {
        let release = AppReleaseInfo.current(bundle: bundle)
        let operatingSystem = processInfo.operatingSystemVersion
        return [
            "Inkstone diagnostics",
            "Version: \(release.version) (\(release.build))",
            "Bundle identifier: \(release.bundleIdentifier)",
            "macOS: \(operatingSystem.majorVersion).\(operatingSystem.minorVersion).\(operatingSystem.patchVersion)",
            "Architecture: \(architecture)",
            "Locale: \(Locale.current.identifier)",
            "Generated: \(ISO8601DateFormatter().string(from: Date()))",
            "Privacy: document names, paths, and contents are not collected."
        ].joined(separator: "\n")
    }

    static func write(to directory: URL, bundle: Bundle = .main) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let destination = directory
            .appendingPathComponent("Inkstone-diagnostics-\(formatter.string(from: Date()))")
            .appendingPathExtension("txt")
        try make(bundle: bundle).write(to: destination, atomically: true, encoding: .utf8)
        return destination
    }

    private static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }
}
