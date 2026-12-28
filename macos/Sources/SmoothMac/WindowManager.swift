import AppKit
import SmoothCore
import SwiftUI

/// Non-activating borderless NSPanel used for the always-floating Smooth bar.
final class FloatingBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Interactive floating NSPanel used for Home, Clipboard, Quick Settings, AI Limits, and Settings.
final class FloatingPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    private let state: SmoothAppState
    private var barPanel: FloatingBarPanel?
    private var popoverPanel: FloatingPopoverPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var screenObserver: NSObjectProtocol?

    init(state: SmoothAppState) {
        self.state = state
        super.init()

        state.onPanelVisibilityChanged = { [weak self] panel in
            self?.syncPopover(panel)
        }
        state.onBarLayoutChanged = { [weak self] in
            self?.repositionBar()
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
                self?.repositionBar()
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
    }

    func showBar() {
        if barPanel == nil {
            let panel = FloatingBarPanel(
                contentRect: NSRect(x: 0, y: 0, width: 1200, height: 68),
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

            let hosting = NSHostingView(rootView: FloatingBarView(state: state))
            hosting.autoresizingMask = [.width, .height]
            panel.contentView = hosting
            barPanel = panel
        }

        repositionBar()
        barPanel?.orderFrontRegardless()
    }

    func toggleBarVisibility() {
        guard let bar = barPanel else {
            showBar()
            return
        }
        if bar.isVisible {
            bar.orderOut(nil)
            state.closePanel()
        } else {
            repositionBar()
            bar.orderFrontRegardless()
        }
    }

    func repositionBar() {
        guard let screen = NSScreen.main, let bar = barPanel else { return }
        let frame = screen.frame
        let visible = screen.visibleFrame
        let barHeight: CGFloat = 68
        let barWidth = min(frame.width - 24, 1440)
        let x = frame.midX - barWidth / 2
        let y: CGFloat

        switch state.config.barEdge {
        case .bottom:
            // Sit cleanly above macOS Dock when Dock is visible, or near bottom edge when Dock is hidden
            let bottomInset = max(visible.minY - frame.minY, 4)
            y = frame.minY + bottomInset + 2
        case .top:
            // Sit right beneath macOS menu bar
            y = visible.maxY - barHeight - 4
        }

        bar.setFrame(NSRect(x: x, y: y, width: barWidth, height: barHeight), display: true)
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
            panel.delegate = self
            popoverPanel = panel
        }

        if let panel = popoverPanel {
            let hosting = NSHostingView(rootView: rootView)
            hosting.frame = NSRect(origin: .zero, size: size)
            panel.contentView = hosting
            repositionPopover(for: active)
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            installDismissMonitors()
        }
    }

    private func repositionPopover(for active: ActivePanel) {
        guard let screen = NSScreen.main, let pop = popoverPanel else { return }
        let size = preferredSize(for: active)
        let barFrame = barPanel?.frame ?? NSRect(x: screen.frame.midX - 400, y: screen.visibleFrame.minY + 8, width: 800, height: 64)
        let x = min(max(screen.frame.midX - size.width / 2, screen.visibleFrame.minX + 12), screen.visibleFrame.maxX - size.width - 12)
        let y: CGFloat
        switch state.config.barEdge {
        case .bottom:
            y = min(barFrame.maxY + 8, screen.visibleFrame.maxY - size.height - 12)
        case .top:
            y = max(barFrame.minY - size.height - 8, screen.visibleFrame.minY + 12)
        }
        pop.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true, animate: false)
    }

    private func preferredSize(for active: ActivePanel) -> NSSize {
        switch active {
        case .home: return NSSize(width: 430, height: 590)
        case .clipboard: return NSSize(width: 680, height: 470)
        case .quickSettings: return NSSize(width: 360, height: 465)
        case .aiLimits: return NSSize(width: 420, height: 420)
        case .cpu, .memory: return NSSize(width: 350, height: 260)
        case .disk: return NSSize(width: 350, height: 230)
        case .weather: return NSSize(width: 380, height: 350)
        case .settings: return NSSize(width: 520, height: 520)
        }
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.state.closePanel()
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
                case .clipboard:
                    ClipboardPanelView(state: state)
                case .quickSettings:
                    QuickSettingsView(state: state)
                case .aiLimits:
                    AILimitsView(state: state)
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
