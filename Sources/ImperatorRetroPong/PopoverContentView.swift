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
    @State private var currentSkin = Skin.current

    var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()
            GameSKView(gameScene: gameScene)
                .frame(width: GameConfig.sceneWidth, height: GameConfig.sceneHeight)
            AppUpdateRow()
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
        VStack(spacing: 8) {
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
            UpdateCheckRow()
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
    private var trackingArea: NSTrackingArea?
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

/// A newer release of the app, from `UpdateChecker`. It opens the release
/// page: installing stays manual. Laid out as imperator-eq's row, between the
/// game and the footer, and absent while the app is current.
struct AppUpdateRow: View {
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        if let update = updates.available {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(AppColors.brand)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Version \(update.version) is out")
                            .font(.system(size: 12, weight: .medium))
                        Text("You have \(UpdateChecker.currentVersion)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Download") { UpdateChecker.open(update.page) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }
}

/// The footer's update controls: the daily check's switch, Check Now, and the
/// last result. Check Now runs even with the switch off, because it is asked
/// for. The panel has no settings window, so this is where they live.
///
/// imperator-eq puts the result beside Check Now. At 280pt there is no room:
/// the label, the switch and Check Now take 215pt of the 248pt the footer has,
/// and "Could not reach GitHub" alone is 113pt. So the result has its own line,
/// and that line is always there, so a check finishing never changes the
/// panel's height.
struct UpdateCheckRow: View {
    @AppStorage(UpdateChecker.enabledKey) private var checkForUpdates = true
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("Check for updates")
                        .font(.caption)
                        .fixedSize()
                    Toggle("", isOn: $checkForUpdates)
                        .toggleStyle(.switch)
                        .scaleEffect(0.55)
                        .tint(AppColors.brand)
                        .labelsHidden()
                        .onChange(of: checkForUpdates) { on in
                            if on { UpdateChecker.shared.checkIfDue() }
                        }
                }
                .foregroundStyle(.primary)
                .opacity(isHovered ? 1.0 : 0.45)
                .animation(.easeInOut(duration: 0.2), value: isHovered)
                .onHover { isHovered = $0 }

                Spacer()

                HoverButton(action: { Task { await UpdateChecker.shared.check() } }) {
                    Text("Check Now")
                        .font(.caption)
                        .fixedSize()
                }
                .disabled(updates.status == .checking)
            }

            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var status: String {
        let current = UpdateChecker.currentVersion
        switch updates.status {
        case .idle: return "Version \(current)"
        case .checking: return "Checking\u{2026}"
        case .upToDate: return "Up to date, version \(current)"
        case .failed: return "Could not reach GitHub"
        case .available(let release): return "Version \(release.version) is available, you have \(current)"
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
            Toggle("", isOn: $isEnabled)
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
