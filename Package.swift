// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WeFlow",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "WeFlow",
            path: "Sources/WeFlow",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
