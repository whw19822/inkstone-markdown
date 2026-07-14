import Foundation

@main
enum ReleaseReadinessRegression {
    static func main() throws {
        let manifestJSON = """
        {
          "schemaVersion": 1,
          "version": "1.1.0",
          "build": 8,
          "minimumSystemVersion": "14.0",
          "publishedAt": "2026-07-14T00:00:00Z",
          "artifact": {
            "fileName": "Inkstone-1.1.0.dmg",
            "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "byteCount": 1234,
            "architecture": "arm64"
          }
        }
        """

        let manifestData: Data
        if let path = CommandLine.arguments.dropFirst().first {
            manifestData = try Data(contentsOf: URL(fileURLWithPath: path))
        } else {
            manifestData = Data(manifestJSON.utf8)
        }
        let manifest = try JSONDecoder().decode(ReleaseManifest.self, from: manifestData)
        let current = AppReleaseInfo(
            version: "1.0.3",
            build: 4,
            bundleIdentifier: "com.inkstone.markdown",
            minimumSystemVersion: "14.0"
        )

        precondition(
            UpdateReadiness.evaluate(
                manifest,
                current: current,
                systemVersion: OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
            ) == .updateAvailable(manifest)
        )
        precondition(
            UpdateReadiness.evaluate(
                manifest,
                current: current,
                systemVersion: OperatingSystemVersion(majorVersion: 13, minorVersion: 6, patchVersion: 0)
            ) == .requiresNewerSystem(manifest)
        )

        let installed = AppReleaseInfo(
            version: manifest.version,
            build: manifest.build,
            bundleIdentifier: "com.inkstone.markdown",
            minimumSystemVersion: "14.0"
        )
        precondition(
            UpdateReadiness.evaluate(
                manifest,
                current: installed,
                systemVersion: OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
            ) == .upToDate
        )
        precondition(DiagnosticsReport.make().contains("document names, paths, and contents are not collected"))
        print("Release readiness regression passed")
    }
}
