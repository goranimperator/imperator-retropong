import AppKit
import SpriteKit
import SwiftUI

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: MenuBarPanel?
    private var gameScene: GameScene?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        UserDefaults.standard.set(0, forKey: "AppleAccentColor")
        ProcessInfo.processInfo.setValue("Imperator RetroPong", forKey: "processName")

        setupStatusItem()

        UpdateChecker.shared.start()

        if CommandLine.arguments.contains("--readme-screenshot") {
            openPanelForScreenshot()
        }
    }

    /// `make readme-screenshot`: opens the panel without a click and prints its
    /// window number, so the Makefile can capture exactly that window with
    /// `screencapture -l` (the real window, material and corners included, not a
    /// render). Nothing is saved; the Makefile quits the app.
    private func openPanelForScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.showPopover()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard let panel = self.panel else { return }
                print("panel-window \(panel.windowNumber)")
                fflush(stdout)
            }
        }
    }

    /// The panel's height comes from its content, so when the content changes
    /// (the UPDATES accordion opens or closes) show it again to refit it and pin
    /// its top edge back under the menu bar. A borderless window that grew on
    /// its own would grow from its bottom-left corner, up into the menu bar.
    private func refitPanel() {
        guard let panel, panel.isShown, let button = statusItem.button else { return }
        panel.show(from: button)
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }

        button.image = StatusItemIcon.make()
        button.toolTip = "Imperator RetroPong"
        button.setAccessibilityLabel("Imperator RetroPong")

        button.target = self
        button.action = #selector(togglePopover)
    }

    /// When the panel last went down while the pointer was over the menu bar
    /// button. A click on the button can take the panel down before the button's
    /// own action runs (the app deactivating, a monitor), and the action then
    /// found no panel and opened it again: the panel closed and came straight
    /// back. That click was the toggle's close, so it must not open anything.
    private var lastCloseOverButton: Date?
    private static let closeThenClickWindow: TimeInterval = 0.5

    @objc private func togglePopover() {
        if panel?.isShown == true {
            closePopover()
            // This close is the toggle itself, not a click that beat it.
            lastCloseOverButton = nil
        } else if let closed = lastCloseOverButton,
                  Date().timeIntervalSince(closed) < Self.closeThenClickWindow {
            lastCloseOverButton = nil
        } else {
            showPopover()
        }
    }

    /// Builds the scene, the content and the window from scratch on every open.
    ///
    /// An `SKView` stops its render loop when its window is ordered out, and it
    /// does not start again in that same window: not by unpausing the scene,
    /// not by unpausing the view, and not by detaching and reattaching the
    /// content. All three were measured. `NSPopover` never hit this because it
    /// built a window per show; this panel has to do the same. The cost is that
    /// the board resets when the panel is reopened.
    private func showPopover() {
        guard let button = statusItem.button else { return }

        let scene = GameScene(size: CGSize(width: GameConfig.sceneWidth, height: GameConfig.sceneHeight))
        scene.scaleMode = .aspectFill
        gameScene = scene

        let contentView = PopoverContentView(
            gameScene: scene,
            aboutAction: { [weak self] in
                self?.closePopover()
                AboutPanelController.show()
            },
            quitAction: { NSApplication.shared.terminate(nil) },
            layoutChanged: { [weak self] in self?.refitPanel() }
        )
        // No contentHeight: the panel measures its content. The game view has a
        // fixed frame in PopoverContentView, so the fitting size is exact, and it
        // takes in the update row and the footer's update controls without a
        // number here going stale every time the footer changes.
        let panel = MenuBarPanel(content: contentView, width: GameConfig.sceneWidth)
        panel.onClose = { [weak self] in self?.releasePanel() }
        self.panel = panel

        // Activate first. Ordering a window front while the app is still
        // inactive leaves the activation to undo it.
        LaunchAtLogin.shared.refresh()
        NSApp.activate(ignoringOtherApps: true)
        panel.show(from: button)
        panel.makeKey()
        // The button un-highlights on mouse-up. One turn later it stays pressed
        // for as long as the panel is up, the way the system's panels do.
        DispatchQueue.main.async { [weak self] in
            if self?.panel?.isShown == true { button.highlight(true) }
        }
    }

    private func closePopover() {
        panel?.close()
    }

    /// Drops the window and the scene once the panel is down, so the next open
    /// builds both again rather than reusing a view that will not draw.
    private func releasePanel() {
        if let window = statusItem.button?.window,
           window.frame.contains(NSEvent.mouseLocation) {
            lastCloseOverButton = Date()
        } else {
            lastCloseOverButton = nil
        }
        gameScene?.isPaused = true
        SoundManager.shared.stop()
        statusItem.button?.highlight(false)
        panel = nil
        gameScene = nil
    }
}
