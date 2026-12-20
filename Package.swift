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
            // Swift 6 with the Xcode 27 template defaults: everything is
            // @MainActor unless it says otherwise, and main actor code that runs
            // off the main thread traps at run time. What can run off the main
            // thread says so, with `nonisolated` (StatusItemIcon) or
            // `@concurrent` (LaunchAtLogin).
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("MemberImportVisibility"),
            ]
        )
    ]
)
