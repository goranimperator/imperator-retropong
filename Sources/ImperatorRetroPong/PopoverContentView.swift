import Observation
import SwiftUI
import SpriteKit
import ServiceManagement

struct PopoverContentView: View {
    let gameScene: GameScene
    let aboutAction: () -> Void
    let quitAction: () -> Void
    /// Tells the owner the content's height changed, so the panel measures it
    /// again. Called after the state that changed it has flipped.
    let layoutChanged: () -> Void
    @State private var currentSkin = Skin.current

    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()
            controlsBand
            Divider()
            GameSKView(gameScene: gameScene)
                .frame(width: GameConfig.sceneWidth, height: GameConfig.sceneHeight)
            UpdatesSection(layoutChanged: layoutChanged)
            Divider()
            footerView
        }
        .frame(width: GameConfig.sceneWidth)
        .background(.black.opacity(0.15))
    }

    /// Brandbook 9.1: the app's own glyph at 16pt and the name, nothing else. The
    /// skins, Reset and Sound sit in the controls band under it.
    private var headerView: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(nsImage: PopoverContentView.headerIcon)
                .renderingMode(.template)
                .foregroundStyle(.white)
                // Brand book 9.1: the glyph is drawn 0.5pt inside its 16pt image on the left and 2.5pt on the right (measured on a capture);
                // pulled out so it sits 16pt from the panel edge and 8pt from the
                // name as drawn.
                .padding(.leading, -0.5)
                .padding(.trailing, -2.5)

            Text("Imperator RetroPong")
                .font(.headline)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// The game's controls in a band of their own, the first band of the body:
    /// the SETTINGS label, the five skins, then Reset and Sound. The icons take
    /// only the room they need; the skins share the rest, wider but no taller, so
    /// the row reads even (Goran, 2026-12-19). They sat in the header until
    /// brandbook 9.1 kept the header to the glyph and the name.
    private var controlsBand: some View {
        // One gap, 8pt, between every part of the row (Goran, 2026-12-19).
        HStack(alignment: .center, spacing: 8) {
            // Brandbook 3.2: a band label is 11pt semibold, uppercase, .secondary.
            Text("SETTINGS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .fixedSize()

            ForEach(Skin.allCases, id: \.self) { skin in
                SkinSwatch(skin: skin, isSelected: currentSkin == skin) {
                    Skin.current = skin
                    currentSkin = skin
                    gameScene.applySkin()
                }
            }

            ResetButton(action: { gameScene.reset() })
                .fixedSize()
            SoundButton()
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Drawn once. The header is rebuilt on every skin change and the glyph
    /// never varies.
    private static let headerIcon = StatusItemIcon.make(size: 16)

    private var footerView: some View {
        HStack {
            LaunchAtLoginToggle()

            Spacer()

            // Brandbook 10.1 names this "About Imperator RetroPong". The full
            // name is the tooltip and the button reads "About", the way the
            // other popover apps do it.
            Button(action: aboutAction) {
                Text("About")
                    .font(.caption)
            }
            .buttonStyle(PressedButtonStyle())
            .help("About Imperator RetroPong")

            Button(action: quitAction) {
                Text("Quit")
                    .font(.caption)
            }
            .buttonStyle(PressedButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct SkinSwatch: View {
    let skin: Skin
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // As wide as the row allows, 14pt tall: the skins share the room the
            // label and the icons leave.
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(skin.color))
                .frame(maxWidth: .infinity)
                .frame(height: 14)
                .shadow(color: isSelected ? Color(skin.color).opacity(0.9) : .clear, radius: 4)
        }
        .buttonStyle(PressedButtonStyle())
        // Half opacity marks the skins that are not chosen; nothing changes
        // under the pointer (brandbook 7.1).
        .opacity(isSelected ? 1.0 : 0.5)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
        .help(skin.rawValue)
        .accessibilityLabel(skin.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct GameSKView: NSViewRepresentable {
    let gameScene: GameScene

    func makeNSView(context: Context) -> GameHostView {
        GameHostView(gameScene: gameScene)
    }

    func updateNSView(_ nsView: GameHostView, context: Context) {}
}

class GameHostView: NSView {
    private let skView: SKView
    private let gameScene: GameScene
    private var localMonitor: Any?

    init(gameScene: GameScene) {
        self.gameScene = gameScene
        self.skView = SKView()
        super.init(frame: .zero)

        skView.allowsTransparency = false
        skView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(skView)
        NSLayoutConstraint.activate([
            skView.leadingAnchor.constraint(equalTo: leadingAnchor),
            skView.trailingAnchor.constraint(equalTo: trailingAnchor),
            skView.topAnchor.constraint(equalTo: topAnchor),
            skView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        skView.presentScene(gameScene)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            setupLocalMonitor()
        } else {
            tearDownLocalMonitor()
        }
    }

    private func setupLocalMonitor() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown]
        ) { [weak self] event in
            self?.handleEvent(event)
            return event
        }
    }

    private func tearDownLocalMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private func handleEvent(_ event: NSEvent) {
        // A local monitor sees events for every window of the app, and the
        // coordinates of a click in another window (About) mean nothing here.
        guard event.window === window else { return }
        let locationInWindow = event.locationInWindow
        let locationInView = skView.convert(locationInWindow, from: nil)
        guard skView.bounds.contains(locationInView) else { return }
        let locationInScene = gameScene.convertPoint(fromView: locationInView)

        if event.type == .leftMouseDown {
            gameScene.handleClick(locationInScene)
        } else {
            gameScene.handleMousePosition(locationInScene)
        }
    }

    // Isolated: the monitor is main actor state, and in Swift 6 mode a plain
    // deinit is nonisolated (as in MenuBarPanel).
    isolated deinit {
        tearDownLocalMonitor()
    }
}

/// The update checker's two rows behind an UPDATES accordion (brandbook 7.4,
/// UPDATE-CHECKER.md): collapsed, the last band of the panel body above the
/// footer divider, and the footer stays the last thing in the panel. Shape and
/// spacing follow imperator-crt-overlay's UpdatesSection.
///
/// It opens itself once per launch as soon as an update is known, because this
/// row is the only place an available update shows for a user who denied the
/// notification permission. Keyed on the known release rather than on the
/// status alone, so an update restored from the last run opens it too.
///
/// No animation, on purpose: the panel resizes its window instantly, and an
/// animated reveal would open the panel around an empty gap.
struct UpdatesSection: View {
    let layoutChanged: () -> Void

    @ObservedObject private var checker = UpdateChecker.shared
    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true
    @State private var updatesExpanded = false
    @State private var autoExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                updatesExpanded.toggle()
                remeasure()
            } label: {
                HStack {
                    // Stays .secondary whatever the status. Brandbook 7.4: #A01818
                    // measures 1.04:1 on this material against the 4.5:1 WCAG AA asks
                    // of small text, so red reads worse than the grey it replaces.
                    // The accordion opening itself carries the news.
                    Text("UPDATES")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(updatesExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(updatesExpanded ? "Expanded" : "Collapsed")
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, updatesExpanded ? 0 : 12)

            if updatesExpanded {
                updateRows
                    .padding(.top, 12)
                    .padding(.bottom, 12)
            }
        }
        .onAppear { expandOnce() }
        .onChange(of: checker.available) { _, _ in
            expandOnce()
            remeasure()
        }
        .onChange(of: checker.status) { _, _ in remeasure() }
    }

    private func expandOnce() {
        guard checker.available != nil, !autoExpanded else { return }
        autoExpanded = true
        updatesExpanded = true
        remeasure()
    }

    /// After the state has flipped, so the panel measures the body it is about
    /// to show and not the one it is leaving.
    private func remeasure() {
        DispatchQueue.main.async { layoutChanged() }
    }

    private var updateRows: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Check for updates")
                    .font(.caption)
                Spacer()
                // anchor: .trailing, because scaleEffect shrinks the drawing and
                // not the layout frame: centred, the switch sits about 12pt in
                // from the edge it is aligned to.
                Toggle("Check for updates", isOn: $checkForUpdates)
                    .toggleStyle(.switch)
                    .tint(AppColors.brand)
                    .scaleEffect(0.55, anchor: .trailing)
                    .labelsHidden()
                    .onChange(of: checkForUpdates) { _, on in
                        if on { checker.checkIfDue() }
                    }
            }
            // Brandbook 7.2: the scaled switch keeps a 24pt layout height.
            .frame(height: 16)
            HStack(spacing: 8) {
                Text(statusText)
                    .font(.caption)
                    // The spec colours this brand red while an update waits. On
                    // this panel that measures about 2:1, far under the 4.5:1
                    // small text needs, so it stays .secondary, as in
                    // imperator-crt-overlay. The header label carries the red.
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let update = checker.available {
                    Button(action: { UpdateChecker.open(update.page) }) {
                        Text("Download")
                            .font(.caption)
                    }
                    .buttonStyle(PressedButtonStyle())
                }
                Button(action: { Task { await checker.check() } }) {
                    Text("Check Now")
                        .font(.caption)
                }
                .buttonStyle(PressedButtonStyle())
                .disabled(checker.status == .checking)
            }
        }
        .padding(.horizontal, 16)
    }

    /// A 280pt row has no room for both versions, so the panel drops the "you
    /// have" half, and says "is out" where the spec says "is available": with
    /// Download and Check Now on the same line, "Version 1.1.3 is available"
    /// truncated to "is availa...".
    private var statusText: String {
        let current = UpdateChecker.currentVersion
        switch checker.status {
        case .idle:
            if let release = checker.available { return "Version \(release.version) is out" }
            return "Version \(current)"
        case .checking: return "Checking\u{2026}"
        case .upToDate: return "Up to date, version \(current)"
        case .failed:
            if let release = checker.available { return "Version \(release.version) is out" }
            return "Could not reach GitHub"
        case .available(let release): return "Version \(release.version) is out"
        }
    }
}

/// Brandbook 7.2: the login item behind the Open at Login switch, one shared value.
@MainActor
@Observable
final class LaunchAtLogin {
    static let shared = LaunchAtLogin()

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Each read takes a ticket, and only the newest may write: a read started before a
    /// click could otherwise land after it and turn the switch back.
    @ObservationIgnored private var generation = 0

    /// One observer for the whole app: each switch used to refresh on every activation.
    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Asks the login items service off the main thread; the answer lands on main.
    func refresh() {
        generation += 1
        let ticket = generation
        Task {
            let enabled = await Self.readStatus()
            guard ticket == generation, isEnabled != enabled else { return }
            isEnabled = enabled
        }
    }

    @concurrent
    nonisolated private static func readStatus() async -> Bool {
        return SMAppService.mainApp.status == .enabled
    }

    /// The click, and the only path that writes.
    func set(_ enabled: Bool) {
        isEnabled = enabled   // the switch follows the click at once
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {}
        // A login item switched off in System Settings needs the user's approval there.
        if enabled, service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refresh()   // what macOS did, not what was asked
    }
}

struct LaunchAtLoginToggle: View {
    private let login = LaunchAtLogin.shared

    var body: some View {
        let isOn = login.isEnabled
        // Brand book 7.2: 8pt from the label to the drawn switch, scaled from the
        // label's side.
        HStack(spacing: 8) {
            Text("Open at Login")
                .font(.caption)
            // A binding with an action, never onChange: the click is the only write.
            Toggle("Open at Login", isOn: Binding(get: { isOn }, set: { login.set($0) }))
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .leading)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        // Brandbook 7.2: held to 16pt so the footer has the same gaps as the header.
        .frame(height: 16)
        .foregroundStyle(.primary)
        // Login Items can change in System Settings: read macOS again whenever it shows.
        .onAppear { login.refresh() }
    }
}

struct SoundButton: View {
    @State private var isEnabled = SoundManager.shared.isEnabled

    var body: some View {
        Button {
            isEnabled.toggle()
            SoundManager.shared.isEnabled = isEnabled
        } label: {
            if let nsImage = Self.soundImage(on: isEnabled, size: 14) {
                Image(nsImage: nsImage)
            }
        }
        // Full opacity on and off (brandbook 7.1): the icon itself shows the state,
        // a speaker with waves or with a cross.
        .buttonStyle(PressedButtonStyle())
        .help("Sound")
        .accessibilityLabel("Sound")
        .accessibilityValue(isEnabled ? "On" : "Off")
    }

    private static let svgOn = """
    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/></svg>
    """

    private static let svgOff = """
    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><line x1="22" y1="9" x2="16" y2="15"/><line x1="16" y1="9" x2="22" y2="15"/></svg>
    """

    static func soundImage(on: Bool, size: CGFloat) -> NSImage? {
        let svg = on ? svgOn : svgOff
        guard let data = svg.data(using: .utf8),
              let image = NSImage(data: data) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: size, height: size)
        return image
    }
}

struct ResetButton: View {
    let action: () -> Void
    @State private var rotation: Double = 0

    var body: some View {
        Button {
            action()
            withAnimation(.interpolatingSpring(stiffness: 60, damping: 8)) {
                rotation -= 360
            }
        } label: {
            if let nsImage = Self.resetImage(size: 14) {
                Image(nsImage: nsImage)
                    .rotationEffect(.degrees(rotation))
            }
        }
        .buttonStyle(PressedButtonStyle())
        .help("Reset")
        .accessibilityLabel("Reset")
    }

    private static let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 0 0-9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M3 12a9 9 0 0 0 9 9 9.75 9.75 0 0 0 6.74-2.74L21 16"/><path d="M16 16h5v5"/></svg>
    """

    static func resetImage(size: CGFloat) -> NSImage? {
        guard let data = svg.data(using: .utf8),
              let image = NSImage(data: data) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: size, height: size)
        return image
    }
}

/// Brandbook 7.1: a button has no hover state. Full opacity at all times; the
/// only feedback is 0.7 while the mouse button is held down.
struct PressedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1.0) : 0.4)
    }
}
