import AppKit
import SmoothCore
import SwiftUI

/// NSHostingView subclass that delivers the VERY FIRST click immediately even when the
/// floating NSPanel is inactive / non-activating (prevents macOS double-click requirement).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Non-activating borderless NSPanel used for the always-floating Smooth bar (one per display).
final class FloatingBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Interactive floating NSPanel used for Launcher, Window Switcher, Home, Clipboard, Quick Settings, AI Limits, and Settings.
final class FloatingPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    private let state: SmoothAppState
    private var barPanels: [FloatingBarPanel] = []
    private var barsHidden: Bool = false
    private var popoverPanel: FloatingPopoverPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var autoHideTimer: Timer?
    private var autoHidden: Bool = false

    init(state: SmoothAppState) {
        self.state = state
        super.init()

        state.onPanelVisibilityChanged = { [weak self] panel in
            self?.syncPopover(panel)
        }
        state.onBarLayoutChanged = { [weak self] in
            self?.rebuildAndPositionBars()
            if let active = self?.state.activePanel {
                self?.repositionPopover(for: active)
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildAndPositionBars()
                if let active = self?.state.activePanel {
                    self?.repositionPopover(for: active)
                }
            }
        }
    }

    deinit {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let mon = globalClickMonitor {
            NSEvent.removeMonitor(mon)
        }
        if let key = localKeyMonitor {
            NSEvent.removeMonitor(key)
        }
        autoHideTimer?.invalidate()
    }

    private func targetScreens() -> [NSScreen] {
        if state.config.showBarOnAllScreens {
            return NSScreen.screens.isEmpty ? [NSScreen.main].compactMap { $0 } : NSScreen.screens
        }
        return [NSScreen.main ?? NSScreen.screens.first].compactMap { $0 }
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    func showBar() {
        barsHidden = false
        rebuildAndPositionBars()
        configureAutoHideTimer()
    }

    func toggleBarVisibility() {
        barsHidden.toggle()
        if barsHidden {
            for panel in barPanels { panel.orderOut(nil) }
            state.closePanel()
        } else {
            rebuildAndPositionBars()
        }
        configureAutoHideTimer()
    }

    private func configureAutoHideTimer() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        if state.config.hideMode == .never || barsHidden {
            setAutoHidden(false)
            return
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateAutoHide()
            }
        }
        timer.tolerance = 0.08
        autoHideTimer = timer
    }

    private func evaluateAutoHide() {
        guard !barsHidden, state.config.hideMode != .never else {
            setAutoHidden(false)
            return
        }
        if state.activePanel != nil {
            setAutoHidden(false)
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = activeScreen() else { return }
        let frame = screen.frame
        let edgeDist: CGFloat
        switch state.config.barEdge {
        case .bottom:
            edgeDist = mouse.y - frame.minY
        case .top:
            edgeDist = frame.maxY - mouse.y
        }

        // Reveal when touching screen edge; stay revealed while pointer stays within 92pt of the edge
        if edgeDist <= 8 || (!autoHidden && edgeDist <= 92) {
            setAutoHidden(false)
            return
        }

        if state.config.hideMode == .always {
            setAutoHidden(true)
            return
        }

        // HideMode.covered: hide only if an on-screen window overlaps the bar strip
        let covered = isBarCoveredByWindow(on: screen)
        setAutoHidden(covered)
    }

    private func isBarCoveredByWindow(on screen: NSScreen) -> Bool {
        let myPID = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        // CGWindow coordinates have origin at top-left of primary screen
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let stripTopCG: CGFloat
        let stripBottomCG: CGFloat
        switch state.config.barEdge {
        case .bottom:
            stripBottomCG = primaryHeight - screen.frame.minY
            stripTopCG = stripBottomCG - 62
        case .top:
            stripTopCG = primaryHeight - screen.frame.maxY + 26
            stripBottomCG = stripTopCG + 62
        }

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let y = b["Y"], let h = b["Height"], let w = b["Width"],
                  w >= 200, h >= 120
            else { continue }
            let winBottom = y + h
            if y < stripBottomCG && winBottom > stripTopCG {
                return true
            }
        }
        return false
    }

    private func setAutoHidden(_ hidden: Bool) {
        guard hidden != autoHidden else { return }
        autoHidden = hidden
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            for panel in barPanels {
                panel.animator().alphaValue = hidden ? 0.0 : 1.0
                panel.ignoresMouseEvents = hidden
            }
        }
    }

    func rebuildAndPositionBars() {
        let screens = targetScreens()

        // Adjust panel count to match connected target screens
        while barPanels.count > screens.count {
            let extra = barPanels.removeLast()
            extra.orderOut(nil)
            extra.close()
        }
        while barPanels.count < screens.count {
            let panel = FloatingBarPanel(
                contentRect: NSRect(x: 0, y: 0, width: 1200, height: 78),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isMovable = false
            panel.hidesOnDeactivate = false
            panel.acceptsMouseMovedEvents = true
            panel.becomesKeyOnlyIfNeeded = true

            let hosting = FirstMouseHostingView(rootView: FloatingBarView(state: state))
            hosting.autoresizingMask = [.width, .height]
            panel.contentView = hosting
            barPanels.append(panel)
        }

        for (panel, screen) in zip(barPanels, screens) {
            let frame = screen.frame
            let visible = screen.visibleFrame
            let barHeight: CGFloat = 76
            let barWidth = min(frame.width - 20, 1440)
            let x = frame.midX - barWidth / 2
            let y: CGFloat

            switch state.config.barEdge {
            case .bottom:
                if state.config.autoHideMacDock {
                    // Sit cleanly at the very bottom edge of the MacBook screen
                    y = frame.minY
                } else {
                    let bottomInset = max(visible.minY - frame.minY, 0)
                    y = frame.minY + bottomInset
                }
            case .top:
                y = visible.maxY - barHeight - 2
            }

            panel.setFrame(NSRect(x: x, y: y, width: barWidth, height: barHeight), display: true)
            if !barsHidden {
                panel.orderFrontRegardless()
            }
        }
        configureAutoHideTimer()
    }

    // MARK: - Floating Popover Panel

    private func syncPopover(_ active: ActivePanel?) {
        guard let active else {
            popoverPanel?.orderOut(nil)
            removeDismissMonitors()
            return
        }

        let size = preferredSize(for: active)
        let rootView = PopoverRouterView(state: state, panel: active)

        if popoverPanel == nil {
            let panel = FloatingPopoverPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.acceptsMouseMovedEvents = true
            panel.delegate = self
            popoverPanel = panel
        }

        if let panel = popoverPanel {
            let hosting = FirstMouseHostingView(rootView: rootView)
            hosting.frame = NSRect(origin: .zero, size: size)
            panel.contentView = hosting
            repositionPopover(for: active)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            installDismissMonitors()
        }
    }

    private func repositionPopover(for active: ActivePanel) {
        guard let screen = activeScreen(), let pop = popoverPanel else { return }
        let size = preferredSize(for: active)
        let x = min(
            max(screen.frame.midX - size.width / 2, screen.visibleFrame.minX + 12),
            screen.visibleFrame.maxX - size.width - 12
        )

        let y: CGFloat
        if active == .windowSwitcher {
            // Alt+Tab style centered vertically on active display
            y = screen.visibleFrame.midY - size.height / 2
        } else {
            let matchingBar = barPanels.first(where: { screen.frame.contains(NSPoint(x: $0.frame.midX, y: $0.frame.midY)) })
            let barFrame = matchingBar?.frame ?? NSRect(x: screen.frame.midX - 400, y: screen.visibleFrame.minY + 8, width: 800, height: 64)
            switch state.config.barEdge {
            case .bottom:
                y = min(barFrame.maxY + 8, screen.visibleFrame.maxY - size.height - 12)
            case .top:
                y = max(barFrame.minY - size.height - 8, screen.visibleFrame.minY + 12)
            }
        }

        pop.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true, animate: false)
    }

    private func preferredSize(for active: ActivePanel) -> NSSize {
        switch active {
        case .home: return NSSize(width: 430, height: 590)
        case .launcher: return NSSize(width: 740, height: 530)
        case .windowSwitcher: return NSSize(width: 860, height: 470)
        case .clipboard: return NSSize(width: 680, height: 470)
        case .quickSettings: return NSSize(width: 360, height: 465)
        case .aiLimits: return NSSize(width: 420, height: 470)
        case .rexAgents: return NSSize(width: 410, height: 390)
        case .cpu, .memory: return NSSize(width: 350, height: 260)
        case .disk: return NSSize(width: 350, height: 230)
        case .weather: return NSSize(width: 380, height: 350)
        case .settings: return NSSize(width: 520, height: 540)
        }
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let loc = NSEvent.mouseLocation
                // Do not fight clicks landing on our own floating bar or active popover
                if let pop = self.popoverPanel, pop.isVisible, pop.frame.contains(loc) {
                    return
                }
                if self.barPanels.contains(where: { $0.isVisible && $0.frame.contains(loc) }) {
                    return
                }
                self.state.closePanel()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in
                    self?.state.closePanel()
                }
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let mon = globalClickMonitor {
            NSEvent.removeMonitor(mon)
            globalClickMonitor = nil
        }
        if let key = localKeyMonitor {
            NSEvent.removeMonitor(key)
            localKeyMonitor = nil
        }
    }
}

struct PopoverRouterView: View {
    @ObservedObject var state: SmoothAppState
    let panel: ActivePanel

    var body: some View {
        GlassContainer(
            palette: state.palette,
            glassStyle: state.config.glass,
            cornerRadius: 22
        ) {
            Group {
                switch panel {
                case .home:
                    HomePanelView(state: state)
                case .launcher:
                    LauncherView(state: state)
                case .windowSwitcher:
                    WindowSwitcherView(state: state)
                case .clipboard:
                    ClipboardPanelView(state: state)
                case .quickSettings:
                    QuickSettingsView(state: state)
                case .aiLimits:
                    AILimitsView(state: state)
                case .rexAgents:
                    RexAgentsView(state: state)
                case .cpu:
                    CPUWidgetView(state: state)
                case .memory:
                    MemoryWidgetView(state: state)
                case .disk:
                    DiskWidgetView(state: state)
                case .weather:
                    WeatherWidgetView(state: state)
                case .settings:
                    SettingsView(state: state)
                }
            }
        }
        .padding(8)
    }
}
