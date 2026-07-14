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
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.8.0")
    ],
    targets: [
        .executableTarget(
            name: "Inkstone",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown")
            ],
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
