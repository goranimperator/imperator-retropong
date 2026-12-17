import SwiftUI
import SpriteKit
import ServiceManagement

extension View {
    func expandTapTarget() -> some View {
        contentShape(Rectangle())
    }
}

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
            GameSKView(gameScene: gameScene)
                .frame(width: GameConfig.sceneWidth, height: GameConfig.sceneHeight)
            UpdatesSection(layoutChanged: layoutChanged)
            Divider()
            footerView
        }
        .frame(width: GameConfig.sceneWidth)
        .background(.black.opacity(0.15))
    }

    private var headerView: some View {
        HStack(alignment: .center, spacing: 8) {
            // The app's own menu bar glyph at 16pt, left of the name, the way
            // imperator-widget-clock and the other popover apps do it.
            // Brandbook 16.1 keeps the sigil out of the header; this is the
            // app's icon, not the sigil.
            Image(nsImage: PopoverContentView.headerIcon)
                .renderingMode(.template)
                .foregroundStyle(.primary)

            Text("RetroPong")
                .font(.headline)
                // Without this the HStack hands the name a narrower proposal
                // than its ideal and it renders as "RetroP...", even though the
                // row measures 44pt of slack. The name is 68pt at .headline and
                // the header leaves 78pt once the icon and the controls are
                // placed, so pinning it to its ideal fits.
                .fixedSize()

            Spacer()

            HStack(spacing: 6) {
                ForEach(Skin.allCases, id: \.self) { skin in
                    SkinSwatch(skin: skin, isSelected: currentSkin == skin) {
                        Skin.current = skin
                        currentSkin = skin
                        gameScene.applySkin()
                    }
                }
            }

            ResetButton(action: { gameScene.reset() })
            SoundButton()
        }
        .frame(height: 20, alignment: .center)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Drawn once. The header is rebuilt on every skin change and the glyph
    /// never varies.
    private static let headerIcon = StatusItemIcon.make(size: 16)

    private var footerView: some View {
        HStack(spacing: 12) {
            LaunchAtLoginToggle()

            Spacer()

            // Brandbook 10.1 names this "About Imperator RetroPong". The row
            // already carries the login toggle inside 280pt, so the full name
            // is the tooltip and the button reads "About", the way the other
            // popover apps do it.
            HoverButton(action: aboutAction) {
                Text("About")
                    .font(.caption)
            }
            .help("About Imperator RetroPong")

            HoverButton(action: quitAction) {
                Text("Quit")
                    .font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct SkinSwatch: View {
    let skin: Skin
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(skin.color))
                .frame(width: 14, height: 14)
                .shadow(color: isSelected ? Color(skin.color).opacity(0.9) : .clear, radius: 4)
        }
        .buttonStyle(.plain)
        .opacity(isHovered || isSelected ? 1.0 : 0.5)
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isSelected)
        .onHover { isHovered = $0 }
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

    deinit {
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
            .padding(.top, 12.5)
            .padding(.bottom, updatesExpanded ? 0 : 12.5)

            if updatesExpanded {
                updateRows
                    .padding(.top, 12)
                    .padding(.bottom, 13)
            }
        }
        .onAppear { expandOnce() }
        .onChange(of: checker.available) { _ in
            expandOnce()
            remeasure()
        }
        .onChange(of: checker.status) { _ in remeasure() }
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
                    .onChange(of: checkForUpdates) { on in
                        if on { checker.checkIfDue() }
                    }
            }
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
                    HoverButton(action: { UpdateChecker.open(update.page) }) {
                        Text("Download")
                            .font(.caption)
                    }
                }
                HoverButton(action: { Task { await checker.check() } }) {
                    Text("Check Now")
                        .font(.caption)
                }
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

struct LaunchAtLoginToggle: View {
    @State private var isEnabled = SMAppService.mainApp.status == .enabled
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text("Open at Login")
                .font(.caption)
            Toggle("Open at Login", isOn: $isEnabled)
                .toggleStyle(.switch)
                .scaleEffect(0.55)
                .tint(AppColors.brand)
                .labelsHidden()
        }
        .foregroundStyle(.primary)
        .opacity(isHovered ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
        .onChange(of: isEnabled) { newValue in
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                isEnabled = SMAppService.mainApp.status == .enabled
            }
        }
    }
}

struct SoundButton: View {
    @State private var isEnabled = SoundManager.shared.isEnabled
    @State private var isHovered = false

    var body: some View {
        Button {
            isEnabled.toggle()
            SoundManager.shared.isEnabled = isEnabled
        } label: {
            if let nsImage = Self.soundImage(on: isEnabled, size: 14) {
                Image(nsImage: nsImage)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .opacity(isHovered || isEnabled ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isEnabled)
        .onHover { isHovered = $0 }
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
    @State private var isHovered = false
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
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .opacity(isHovered ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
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

struct HoverButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label()
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .opacity(isHovered ? 1.0 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: isHovered)
        .onHover { isHovered = $0 }
    }
}
