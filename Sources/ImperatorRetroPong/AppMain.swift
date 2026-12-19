import AppKit

// Menu bar only: no Dock icon, no main window. LSUIElement in Info.plist is what
// keeps the tile out of the Dock, because LaunchServices decides on the tile at
// launch and a policy change from main() arrives too late. The call below is
// still needed for the app switcher, and it is what makes the popover behave as
// an accessory window.
@main
@MainActor
struct ImperatorRetroPongApp {
    /// NSApplication holds its delegate weakly, so keep a strong reference.
    static let delegate = AppDelegate()

    static func main() {
        if CommandLine.arguments.contains("--about-check") {
            exit(AboutCheck.run())
        }
        if CommandLine.arguments.contains("--update-check") {
            exit(UpdateCheck.run())
        }
        // An unrecognised flag must not fall through to `run()`. That launches a
        // second copy of the app with a second menu bar icon, and an unknown
        // flag is exactly what an older installed binary sees when a new check
        // is run against it.
        // `--readme-screenshot` is the one flag that starts the app: it opens the
        // panel and prints its window number for `make readme-screenshot`.
        if let unknown = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("-") && $0 != "--readme-screenshot" }) {
            FileHandle.standardError.write(
                "ImperatorRetroPong: unknown option \(unknown)\n".data(using: .utf8)!
            )
            FileHandle.standardError.write(
                "usage: ImperatorRetroPong [--about-check|--update-check|--readme-screenshot]\n".data(using: .utf8)!
            )
            exit(2)
        }

        let application = NSApplication.shared
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}
