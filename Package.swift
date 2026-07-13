// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "Inkstone",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Inkstone", targets: ["Inkstone"])
    ],
    targets: [
        .executableTarget(
            name: "Inkstone",
            path: "Sources/Inkstone",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit")
            ]
        )
    ]
)
