import AppKit
import Combine
import UserNotifications

/// Tells the user when a newer release is out.
///
/// Once a day, it asks GitHub for the latest published release of this repo
/// and compares its tag with the running version. That one request is the
/// app's only network traffic, and nothing goes with it but the app's name and
/// version as the User-Agent GitHub requires. A newer version shows as a row
/// above the panel's footer and as one macOS notification per version; clicking
/// either opens the release page. Installing stays manual, as the README's
/// Install section describes: this app is not notarized, so it does not replace
/// itself.
///
/// The notification permission is asked for the first time there is an update
/// to report, not at first launch. The footer's Check for updates switch turns
/// the daily check off.
///
/// Ported from imperator-dockfolders. That version is `@Observable`, which
/// needs macOS 14; this app keeps a macOS 13 minimum, so the checker is an
/// `ObservableObject` and the views hold it as an `@ObservedObject`. Nothing
/// else about it differs.
@MainActor
final class UpdateChecker: NSObject, ObservableObject {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case failed
        case available(Release)
    }

    @Published private(set) var status: Status = .idle

    /// The newest release this app knows to be out, kept apart from `status`.
    /// A later check passes through `.checking` and can end in `.failed`, and
    /// neither says the update went away; only an up-to-date answer does. It is
    /// stored, so a relaunch inside the 24-hour window still shows the row.
    @Published private(set) var knownRelease: Release?

    /// The newer release, if there is one. Drives the row above the footer.
    var available: Release? { knownRelease }

    // The three lines that differ per app. `repoSlug` is the name GitHub uses,
    // checked with `gh api repos/goranimperator/imperator-retropong --jq .full_name`.
    private static let repoSlug = "goranimperator/imperator-retropong"
    private static let appName = "Imperator RetroPong"
    private static let userAgentName = "Imperator-RetroPong"

    static let enabledKey = "checkForUpdates"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let notifiedKey = "notifiedUpdateVersion"
    private static let knownVersionKey = "knownUpdateVersion"
    private static let knownPageKey = "knownUpdatePage"
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let latestURL = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest")!

    private var timer: Timer?

    /// On by default; read through `object(forKey:)` because `bool(forKey:)`
    /// reports an unset key as false.
    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        restoreKnownRelease()
        // An hourly tick that only checks once a day has passed, so a Mac that
        // slept through the 24-hour mark still checks soon after it wakes, and
        // a failed check is retried within the hour.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in UpdateChecker.shared.checkIfDue() }
        }
        checkIfDue()
    }

    func checkIfDue() {
        guard isEnabled else { return }
        let last = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        guard Date().timeIntervalSince1970 - last >= Self.interval else { return }
        Task { await check() }
    }

    /// Checks now. The footer's Check Now calls this directly, which is an
    /// explicit request and so runs even with the daily check switched off.
    func check() async {
        guard status != .checking else { return }
        status = .checking

        var request = URLRequest(url: Self.latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("\(Self.userAgentName)/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                status = .failed
                return
            }
            let latest = try JSONDecoder().decode(LatestRelease.self, from: data)
            // Only a successful check counts toward the daily interval, so a
            // failure is retried on the next hourly tick.
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)

            let version = latest.tagName.hasPrefix("v") ? String(latest.tagName.dropFirst()) : latest.tagName
            guard Self.isNewer(version, than: Self.currentVersion) else {
                status = .upToDate
                setKnownRelease(nil)
                return
            }
            let release = Release(version: version, page: latest.htmlURL)
            setKnownRelease(release)
            status = .available(release)
            await notifyOnce(release)
        } catch {
            status = .failed
        }
    }

    private func setKnownRelease(_ release: Release?) {
        knownRelease = release
        let defaults = UserDefaults.standard
        defaults.set(release?.version, forKey: Self.knownVersionKey)
        defaults.set(release?.page.absoluteString, forKey: Self.knownPageKey)
    }

    /// Brings back the release a previous run found, unless the app has since
    /// caught up with it. The page comes from storage, so it goes through the
    /// same github.com check as any other link before it is shown.
    private func restoreKnownRelease() {
        let defaults = UserDefaults.standard
        guard let version = defaults.string(forKey: Self.knownVersionKey),
              let page = defaults.string(forKey: Self.knownPageKey).flatMap(URL.init(string:)),
              page.scheme == "https", page.host == "github.com",
              Self.isNewer(version, than: Self.currentVersion) else {
            setKnownRelease(nil)
            return
        }
        knownRelease = Release(version: version, page: page)
    }

    /// Opens a release page, and only a GitHub page over HTTPS: the link comes
    /// from a network response, and nothing else should be opened from it.
    static func open(_ url: URL) {
        guard url.scheme == "https", url.host == "github.com" else { return }
        NSWorkspace.shared.open(url)
    }

    /// Numeric comparison, component by component, so 1.0.10 is newer than
    /// 1.0.9. A missing component counts as 0. A suffix after `-` or `+` is
    /// dropped (`1.2.0-rc1` reads as 1.2.0), and a tag that still has a
    /// non-numeric component is not an update: it is not a version we can order.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ text: String) -> [Int]? {
            let core = text.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? text
            let numbers = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return numbers.contains(where: { $0 == nil }) ? nil : numbers.compactMap { $0 }
        }
        guard let a = parts(candidate), let b = parts(current) else { return false }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// One notification per version, and the permission question only once
    /// there is something to say.
    private func notifyOnce(_ release: Release) async {
        guard UserDefaults.standard.string(forKey: Self.notifiedKey) != release.version else { return }
        // Recorded before the question, whatever the answer: a denied permission
        // would otherwise ask again on every daily check for the same release.
        UserDefaults.standard.set(release.version, forKey: Self.notifiedKey)
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }

        let content = UNMutableNotificationContent()
        content.title = "\(Self.appName) \(release.version) is available"
        content.body = "You have \(Self.currentVersion). Click to open the release page."
        content.userInfo = ["url": release.page.absoluteString]
        let request = UNNotificationRequest(identifier: "update-\(release.version)", content: content, trigger: nil)
        try? await center.add(request)
    }
}

extension UpdateChecker: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let string = response.notification.request.content.userInfo["url"] as? String,
              let url = URL(string: string) else { return }
        await MainActor.run { UpdateChecker.open(url) }
    }

    /// Show the banner even when the app is frontmost.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// The two fields of GitHub's "latest release" response the check uses.
private struct LatestRelease: Decodable {
    let tagName: String
    let htmlURL: URL

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}
