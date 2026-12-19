// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "ImperatorRetroPong",
    platforms: [
        .macOS("27.3")
    ],
    targets: [
        .executableTarget(
            name: "ImperatorRetroPong",
            path: "Sources/ImperatorRetroPong",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
