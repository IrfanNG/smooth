import AppKit
import SmoothCore

@main
@MainActor
struct SmoothMacEntry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--version") {
            print("Smooth 0.6.0-mac3")
            return
        }
        if let idx = args.firstIndex(of: "--set-antigravity-quota"), idx + 1 < args.count,
           let used5h = Double(args[idx + 1]) {
            let used7d = (idx + 2 < args.count) ? Double(args[idx + 2]) : nil
            AIUsageService.writeAntigravityQuota(fiveHourUsed: used5h, sevenDayUsed: used7d)
            print("Updated Antigravity (Google AI Pro) quota snapshot.")
            return
        }
        if args.contains("--restore-dock") {
            AppsService.restoreDockIfNeeded()
            print("Restored macOS Dock state.")
            return
        }
        if let idx = args.firstIndex(of: "--render-previews"), idx + 1 < args.count {
            PreviewRenderer.renderAll(to: args[idx + 1])
            return
        }

        let tryMode = args.contains("--try")
        let app = NSApplication.shared
        let delegate = SmoothAppDelegate(tryMode: tryMode)
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class SmoothAppDelegate: NSObject, NSApplicationDelegate {
    private let tryMode: Bool
    private var state: SmoothAppState!
    private var windowManager: WindowManager!
    private var hotkeyService: HotkeyService!
    private var statusItem: NSStatusItem?

    init(tryMode: Bool = false) {
        self.tryMode = tryMode
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        state = SmoothAppState()
        windowManager = WindowManager(state: state)

        // Restore Dock cleanly even on SIGTERM / SIGINT
        signal(SIGTERM) { _ in
            AppsService.restoreDockIfNeeded()
            exit(0)
        }
        signal(SIGINT) { _ in
            AppsService.restoreDockIfNeeded()
            exit(0)
        }

        if !tryMode && state.config.autoHideMacDock {
            AppsService.setDockAutoHideEnabled(true, barEdge: state.config.barEdge)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.windowManager.rebuildAndPositionBars()
            }
        }

        setupMenuBarItem()
        windowManager.showBar()

        hotkeyService = HotkeyService { [weak self] hk in
            Task { @MainActor in
                switch hk {
                case .launcher:
                    self?.state.togglePanel(.launcher)
                case .windowSwitcher:
                    self?.state.togglePanel(.windowSwitcher)
                case .homePill:
                    self?.state.togglePanel(.home)
                case .clipboard:
                    self?.state.togglePanel(.clipboard)
                case .quickSettings:
                    self?.state.togglePanel(.quickSettings)
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppsService.restoreDockIfNeeded()
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Smooth")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Launcher & Search (⌥Space)", action: #selector(openLauncher), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Window Switcher (⌥Tab)", action: #selector(openSwitcher), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Home Panel (⌥H)", action: #selector(openHome), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Clipboard Stash (⌥V)", action: #selector(openClipboard), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Quick Settings (⌥A)", action: #selector(openQuickSettings), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "AI Plan Limits (Antigravity / Claude / Codex)", action: #selector(openAILimits), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Rex Terminal Agents", action: #selector(openRexAgents), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Show / Hide Bar", action: #selector(toggleBar), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Restore macOS Dock", action: #selector(restoreDock), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Smooth", action: #selector(quitApp), keyEquivalent: "q"))

        for entry in menu.items {
            entry.target = self
        }
        item.menu = menu
        statusItem = item
    }

    @objc private func openLauncher() { state.togglePanel(.launcher) }
    @objc private func openSwitcher() { state.togglePanel(.windowSwitcher) }
    @objc private func openHome() { state.togglePanel(.home) }
    @objc private func openClipboard() { state.togglePanel(.clipboard) }
    @objc private func openQuickSettings() { state.togglePanel(.quickSettings) }
    @objc private func openAILimits() { state.togglePanel(.aiLimits) }
    @objc private func openRexAgents() { state.togglePanel(.rexAgents) }
    @objc private func openSettings() { state.togglePanel(.settings) }
    @objc private func toggleBar() { windowManager.toggleBarVisibility() }
    @objc private func restoreDock() {
        state.updateConfig { $0.autoHideMacDock = false }
        AppsService.restoreDockIfNeeded()
    }
    @objc private func quitApp() {
        AppsService.restoreDockIfNeeded()
        NSApp.terminate(nil)
    }
}
