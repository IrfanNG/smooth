import AppKit
import SmoothCore
import SwiftUI
import UniformTypeIdentifiers

/// The floating row of Smooth glass islands centered along the bottom (or top) of the MacBook screen.
/// Drag any island onto another to reorder them live.
struct FloatingBarView: View {
    @ObservedObject var state: SmoothAppState
    @State private var hoveredIsland: IslandKind? = nil
    @State private var draggingIsland: IslandKind? = nil

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(state.config.enabledIslands) { island in
                islandView(for: island)
                    .opacity(draggingIsland == island ? 0.55 : 1.0)
                    .onDrag {
                        draggingIsland = island
                        return NSItemProvider(object: island.rawValue as NSString)
                    }
                    .onDrop(
                        of: [UTType.text],
                        delegate: IslandReorderDropDelegate(
                            target: island,
                            dragging: $draggingIsland,
                            state: state
                        )
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, state.config.barEdge == .bottom ? 10 : 8)
        .padding(.top, state.config.barEdge == .top ? 10 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: state.config.barEdge == .bottom ? .bottom : .top)
    }

    @ViewBuilder
    private func islandView(for kind: IslandKind) -> some View {
        switch kind {
        case .cpu:
            cpuIsland
        case .memory:
            memoryIsland
        case .status:
            statusIsland
        case .pill:
            DynamicPillView(state: state)
        case .apps:
            appsIsland
        case .ai:
            aiLimitsIsland
        case .disk:
            diskIsland
        }
    }

    // MARK: - CPU Island

    private var cpuIsland: some View {
        Button {
            state.togglePanel(.cpu)
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: 20,
                isHovered: hoveredIsland == .cpu || state.activePanel == .cpu
            ) {
                HStack(spacing: 8) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(pal.dim.swiftUI)
                    Text("\(Int((state.monitor.stats.cpuUsage * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                        .monospacedDigit()
                        .frame(minWidth: 28, alignment: .trailing)
                    SmoothSparkline(
                        samples: Array(state.monitor.stats.cpuHistory.suffix(18)),
                        color: pal.loadColor(for: state.monitor.stats.cpuUsage).swiftUI
                    )
                    .frame(width: 34, height: 14)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
            }
            .scaleEffect(hoveredIsland == .cpu ? 1.03 : 1.0)
            .animation(state.motion.followAnimation, value: hoveredIsland == .cpu)
        }
        .buttonStyle(.plain)
        .onHover { hoveredIsland = $0 ? .cpu : (hoveredIsland == .cpu ? nil : hoveredIsland) }
    }

    // MARK: - Memory Island

    private var memoryIsland: some View {
        let ratio = state.monitor.stats.memoryUsedFraction
        return Button {
            state.togglePanel(.memory)
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: 20,
                isHovered: hoveredIsland == .memory || state.activePanel == .memory
            ) {
                HStack(spacing: 7) {
                    SmoothRingGauge(
                        progress: ratio,
                        color: pal.loadColor(for: ratio).swiftUI,
                        trackColor: pal.loadTrack(for: ratio).swiftUI,
                        lineWidth: 2.6,
                        size: 20
                    )
                    Text("\(Int((ratio * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                        .monospacedDigit()
                    Text(ByteFormatting.short(state.monitor.stats.memoryUsedBytes))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(pal.dim.swiftUI)
                        .monospacedDigit()
                }
                .padding(.horizontal, 11)
                .frame(height: 40)
            }
            .scaleEffect(hoveredIsland == .memory ? 1.03 : 1.0)
            .animation(state.motion.followAnimation, value: hoveredIsland == .memory)
        }
        .buttonStyle(.plain)
        .onHover { hoveredIsland = $0 ? .memory : (hoveredIsland == .memory ? nil : hoveredIsland) }
    }

    // MARK: - Status, Weather & Clock Island

    private var statusIsland: some View {
        GlassContainer(
            palette: pal,
            glassStyle: state.config.glass,
            cornerRadius: 20,
            isHovered: hoveredIsland == .status || state.activePanel == .quickSettings || state.activePanel == .weather
        ) {
            HStack(spacing: 10) {
                if let weather = state.weather.forecast {
                    Button {
                        state.togglePanel(.weather)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: weather.symbolName)
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 12.5))
                            Text(formattedTemp(weather.temperatureC))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(pal.text.swiftUI)
                                .monospacedDigit()
                        }
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    state.togglePanel(.quickSettings)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: state.audio.wifiConnected ? "wifi" : "wifi.slash")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(state.audio.wifiConnected ? pal.text.swiftUI : pal.faint.swiftUI)

                        Image(systemName: state.audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(pal.text.swiftUI)

                        if state.monitor.stats.battery.hasBattery {
                            HStack(spacing: 3) {
                                Image(systemName: batteryIconName)
                                    .font(.system(size: 12))
                                    .foregroundStyle(batteryColor)
                                Text("\(state.monitor.stats.battery.percentage)%")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(pal.dim.swiftUI)
                                    .monospacedDigit()
                            }
                        }

                        HStack(spacing: 5) {
                            Text(formattedDate)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(pal.dim.swiftUI)
                            Text(formattedTime)
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(pal.text.swiftUI)
                                .monospacedDigit()
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 13)
            .frame(height: 40)
        }
        .scaleEffect(hoveredIsland == .status ? 1.02 : 1.0)
        .animation(state.motion.followAnimation, value: hoveredIsland == .status)
        .onHover { hoveredIsland = $0 ? .status : (hoveredIsland == .status ? nil : hoveredIsland) }
    }

    // MARK: - Apps Island (MacBook Dock Replacement / Companion)

    private var appsIsland: some View {
        GlassContainer(
            palette: pal,
            glassStyle: state.config.glass,
            cornerRadius: 20,
            isHovered: hoveredIsland == .apps
        ) {
            HStack(spacing: 4) {
                // Start / Launcher anchor on left of Apps island
                Button {
                    state.togglePanel(.launcher)
                } label: {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(state.activePanel == .launcher ? pal.accent.swiftUI : pal.dim.swiftUI)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle().fill(state.activePanel == .launcher ? pal.raised.swiftUI : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("Launcher & Search (⌥Space)")
                .contextMenu {
                    Button("Launcher & Search (⌥Space)") { state.togglePanel(.launcher) }
                    Button("Window Switcher (⌥Tab)") { state.togglePanel(.windowSwitcher) }
                    Button("Clipboard Stash (⌥V)") { state.togglePanel(.clipboard) }
                }

                ForEach(state.apps.apps.prefix(12)) { app in
                    AppIconButton(app: app, state: state)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 40)
        }
        .onHover { hoveredIsland = $0 ? .apps : (hoveredIsland == .apps ? nil : hoveredIsland) }
    }

    // MARK: - AI Plan Limits Island

    private var aiLimitsIsland: some View {
        let now = Int64(state.now.timeIntervalSince1970)
        let seats = AIUsageParser.seats(config: state.config.ai, plans: state.aiUsage.plans)
        let barPlans: [(AIPlan, AIWindow)] = zip(state.aiUsage.plans, seats).compactMap { pair in
            guard pair.1 == .bar,
                  let win = pair.0.mainWindow(choice: state.config.ai.number, now: now)
            else { return nil }
            return (pair.0, win)
        }

        return Button {
            state.togglePanel(.aiLimits)
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: 20,
                isHovered: hoveredIsland == .ai || state.activePanel == .aiLimits
            ) {
                HStack(spacing: 7) {
                    if barPlans.isEmpty {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(pal.accent.swiftUI)
                        Text("AI")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(pal.dim.swiftUI)
                    } else {
                        ForEach(barPlans, id: \.0.id) { plan, win in
                            let usedFrac = win.used / 100.0
                            let shown = state.config.ai.shownRatio(usedFraction: usedFrac)
                            HStack(spacing: 4) {
                                SmoothRingGauge(
                                    progress: shown,
                                    color: pal.loadColor(for: usedFrac).swiftUI,
                                    trackColor: pal.loadTrack(for: usedFrac).swiftUI,
                                    lineWidth: 2.5,
                                    size: 19
                                )
                                if state.config.ai.detail != .rings {
                                    if state.config.ai.detail == .names {
                                        Text(plan.name)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(pal.dim.swiftUI)
                                    }
                                    Text("\(Int((shown * 100).rounded()))%")
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(pal.text.swiftUI)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 40)
            }
            .scaleEffect(hoveredIsland == .ai ? 1.03 : 1.0)
            .animation(state.motion.followAnimation, value: hoveredIsland == .ai)
        }
        .buttonStyle(.plain)
        .help("AI Plan Limits (Antigravity, Claude, Codex, Custom)")
        .onHover { hoveredIsland = $0 ? .ai : (hoveredIsland == .ai ? nil : hoveredIsland) }
    }

    // MARK: - Disk Island

    private var diskIsland: some View {
        let primary = state.monitor.stats.disks.first
        let used = primary?.usedFraction ?? 0
        let freeText = primary.map { ByteFormatting.short($0.freeBytes) } ?? "—"

        return Button {
            state.togglePanel(.disk)
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: 20,
                isHovered: hoveredIsland == .disk || state.activePanel == .disk
            ) {
                HStack(spacing: 7) {
                    SmoothRingGauge(
                        progress: used,
                        color: pal.loadColor(for: used).swiftUI,
                        trackColor: pal.loadTrack(for: used).swiftUI,
                        lineWidth: 2.4,
                        size: 19
                    )
                    Text(freeText)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                        .monospacedDigit()
                    Text("free")
                        .font(.system(size: 11))
                        .foregroundStyle(pal.dim.swiftUI)
                }
                .padding(.horizontal, 11)
                .frame(height: 40)
            }
            .scaleEffect(hoveredIsland == .disk ? 1.03 : 1.0)
            .animation(state.motion.followAnimation, value: hoveredIsland == .disk)
        }
        .buttonStyle(.plain)
        .onHover { hoveredIsland = $0 ? .disk : (hoveredIsland == .disk ? nil : hoveredIsland) }
    }

    // MARK: - Formatting Helpers

    private var formattedDate: String {
        let df = DateFormatter()
        df.dateFormat = "EEE d"
        return df.string(from: state.now)
    }

    private var formattedTime: String {
        let df = DateFormatter()
        df.dateFormat = state.config.show24HourClock ? "HH:mm" : "h:mm a"
        return df.string(from: state.now)
    }

    private func formattedTemp(_ c: Double) -> String {
        if state.config.weather.useFahrenheit {
            return "\(Int((c * 9 / 5 + 32).rounded()))°"
        }
        return "\(Int(c.rounded()))°"
    }

    private var batteryIconName: String {
        let b = state.monitor.stats.battery
        if b.isCharging { return "battery.100.bolt" }
        switch b.percentage {
        case 85...100: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 15..<35: return "battery.25"
        default: return "battery.0"
        }
    }

    private var batteryColor: Color {
        let b = state.monitor.stats.battery
        if b.isCharging { return pal.good.swiftUI }
        if b.percentage <= 15 { return pal.bad.swiftUI }
        if b.percentage <= 25 { return pal.warn.swiftUI }
        return pal.text.swiftUI
    }
}

private struct AppIconButton: View {
    let app: DockAppItem
    @ObservedObject var state: SmoothAppState
    @State private var hovered = false
    @State private var pressed = false

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        Button {
            pressed = true
            state.apps.activateOrLaunch(app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                pressed = false
            }
        } label: {
            VStack(spacing: 2) {
                Image(nsImage: state.apps.icon(for: app))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 26, height: 26)
                    .scaleEffect(pressed ? 0.88 : (hovered ? 1.24 : 1.0))
                    .offset(y: hovered ? -3 : 0)
                    .animation(state.motion.followAnimation, value: hovered)
                    .animation(state.motion.feedbackAnimation, value: pressed)

                Capsule()
                    .fill(app.isActive ? pal.accent.swiftUI : (app.isRunning ? pal.dim.swiftUI : Color.clear))
                    .frame(width: app.isActive ? 10 : 4, height: 2.5)
                    .animation(state.motion.followAnimation, value: app.isActive)
            }
            .frame(width: 32, height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(app.name)
        .onHover { hovered = $0 }
        .contextMenu {
            Button(app.isRunning ? "Show / Focus" : "Open") {
                state.apps.activateOrLaunch(app)
            }
            Button(app.isPinned ? "Unpin from Bar" : "Pin to Bar") {
                state.togglePinApp(app.id)
            }
            if app.bundleURL != nil {
                Button("Show in Finder") {
                    state.apps.revealInFinder(app)
                }
            }
            if app.isRunning {
                Divider()
                Button("Quit \(app.name)") {
                    state.apps.quit(app)
                }
            }
        }
    }
}

@MainActor
private struct IslandReorderDropDelegate: DropDelegate {
    let target: IslandKind
    @Binding var dragging: IslandKind?
    let state: SmoothAppState

    func dropEntered(info: DropInfo) {
        guard let dragged = dragging, dragged != target else { return }
        withAnimation(state.motion.followAnimation) {
            state.moveIsland(dragged, before: target)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
