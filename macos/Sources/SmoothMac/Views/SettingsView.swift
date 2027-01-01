import SmoothCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: SmoothAppState
    @State private var cityQuery: String = ""

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Smooth for macOS")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                    Spacer()
                    Text("v0.6.0-mac3")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(pal.dim.swiftUI)
                }

                settingsGroup("Appearance") {
                    pickerRow("Theme", selection: Binding(
                        get: { state.config.theme },
                        set: { val in state.updateConfig { $0.theme = val } }
                    ))
                    pickerRow("Glass", selection: Binding(
                        get: { state.config.glass },
                        set: { val in state.updateConfig { $0.glass = val } }
                    ))
                    toggleRow("Accent follows wallpaper", isOn: Binding(
                        get: { state.config.followWallpaperAccent },
                        set: { val in state.updateConfig { $0.followWallpaperAccent = val } }
                    ))
                    pickerRow("Motion style", selection: Binding(
                        get: { state.config.motionStyle },
                        set: { val in state.updateConfig { $0.motionStyle = val } }
                    ))
                    pickerRow("Motion speed", selection: Binding(
                        get: { state.config.motionSpeed },
                        set: { val in state.updateConfig { $0.motionSpeed = val } }
                    ))
                }

                settingsGroup("Bar & macOS Dock") {
                    pickerRow("Position", selection: Binding(
                        get: { state.config.barEdge },
                        set: { val in state.updateConfig { $0.barEdge = val } }
                    ))
                    pickerRow("Auto-hide bar", selection: Binding(
                        get: { state.config.hideMode },
                        set: { val in state.updateConfig { $0.hideMode = val } }
                    ))
                    toggleRow("Show bar on every display", isOn: Binding(
                        get: { state.config.showBarOnAllScreens },
                        set: { val in state.updateConfig { $0.showBarOnAllScreens = val } }
                    ))
                    toggleRow("Auto-hide macOS Dock while Smooth runs", isOn: Binding(
                        get: { state.config.autoHideMacDock },
                        set: { val in state.updateConfig { $0.autoHideMacDock = val } }
                    ))
                    toggleRow("Show Wi-Fi, battery & clock on bar", isOn: Binding(
                        get: { state.config.showRedundantMenuBarStats },
                        set: { val in state.updateConfig { $0.showRedundantMenuBarStats = val } }
                    ))
                    toggleRow("24-hour clock", isOn: Binding(
                        get: { state.config.show24HourClock },
                        set: { val in state.updateConfig { $0.show24HourClock = val } }
                    ))
                    pickerRow("Web search", selection: Binding(
                        get: { state.config.searchEngine },
                        set: { val in state.updateConfig { $0.searchEngine = val } }
                    ))
                }

                settingsGroup("AI Usage & Rex Terminal") {
                    toggleRow("Antigravity (Google AI Pro)", isOn: Binding(
                        get: { state.config.ai.antigravity },
                        set: { val in state.updateConfig { $0.ai.antigravity = val } }
                    ))
                    toggleRow("Claude (Desktop & Code)", isOn: Binding(
                        get: { state.config.ai.claude },
                        set: { val in state.updateConfig { $0.ai.claude = val } }
                    ))
                    toggleRow("Codex CLI", isOn: Binding(
                        get: { state.config.ai.codex },
                        set: { val in state.updateConfig { $0.ai.codex = val } }
                    ))
                    pickerRow("Rex Terminal alerts", selection: Binding(
                        get: { state.config.ai.rexAgents },
                        set: { val in state.updateConfig { $0.ai.rexAgents = val } }
                    ))
                    HStack {
                        Text("Rex Lua Hook (~/.config/rex/init.lua)")
                            .font(.system(size: 12))
                            .foregroundStyle(pal.dim.swiftUI)
                        Spacer()
                        Button("Copy Hook") {
                            state.clipboard.copyTextToPasteboard(RexTerminalService.luaHookSnippet)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(pal.accent.swiftUI)
                    }
                }

                settingsGroup("Islands & Order") {
                    ForEach(IslandKind.allCases) { island in
                        let idx = state.config.enabledIslands.firstIndex(of: island)
                        HStack(spacing: 8) {
                            Text(island.title)
                                .font(.system(size: 12.5))
                                .foregroundStyle(pal.text.swiftUI)
                            Spacer()
                            if let i = idx {
                                Button {
                                    if i > 0 {
                                        state.moveIsland(island, before: state.config.enabledIslands[i - 1])
                                    }
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(i > 0 ? pal.dim.swiftUI : pal.faint.swiftUI.opacity(0.4))
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(pal.well.swiftUI))
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(i == 0)

                                Button {
                                    if i + 1 < state.config.enabledIslands.count {
                                        state.moveIsland(state.config.enabledIslands[i + 1], before: island)
                                    }
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(i + 1 < state.config.enabledIslands.count ? pal.dim.swiftUI : pal.faint.swiftUI.opacity(0.4))
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(pal.well.swiftUI))
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(i + 1 >= state.config.enabledIslands.count)
                            }
                            SmoothToggle(
                                isOn: Binding(
                                    get: { state.config.enabledIslands.contains(island) },
                                    set: { on in
                                        guard !island.isFixed else { return }
                                        state.updateConfig { cfg in
                                            if on {
                                                if !cfg.enabledIslands.contains(island) {
                                                    cfg.enabledIslands.append(island)
                                                }
                                            } else {
                                                cfg.enabledIslands.removeAll { $0 == island }
                                            }
                                        }
                                    }
                                ),
                                palette: pal,
                                animation: state.motion.feedbackAnimation
                            )
                            .disabled(island.isFixed)
                            .opacity(island.isFixed ? 0.55 : 1.0)
                        }
                    }
                }

                settingsGroup("Weather City") {
                    HStack(spacing: 8) {
                        TextField(state.config.weather.cityName, text: $cityQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundStyle(pal.text.swiftUI)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(pal.well.swiftUI))
                        Button("Set") {
                            let q = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !q.isEmpty else { return }
                            state.weather.lookupCity(q) { name, lat, lon in
                                state.updateConfig { cfg in
                                    cfg.weather.cityName = name
                                    cfg.weather.latitude = lat
                                    cfg.weather.longitude = lon
                                }
                                cityQuery = ""
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.accent.swiftUI)
                    }
                }

                settingsGroup("Global Shortcuts") {
                    shortcutRow("Launcher & Search", "⌥ Space")
                    shortcutRow("Window Switcher", "⌥ Tab")
                    shortcutRow("Home Panel", "⌥ H")
                    shortcutRow("Clipboard Stash", "⌥ V")
                    shortcutRow("Quick Settings", "⌥ A")
                }

                settingsGroup("Updates") {
                    toggleRow("Check GitHub Releases for updates", isOn: Binding(
                        get: { state.config.checkForUpdates },
                        set: { val in state.updateConfig { $0.checkForUpdates = val } }
                    ))
                    HStack {
                        if let rel = state.updater.availableRelease {
                            Text("Smooth \(rel.version) is available")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(pal.accent.swiftUI)
                            Spacer()
                            Button("Download") {
                                state.updater.openDownload()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(pal.onAccent.swiftUI)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(pal.accent.swiftUI))
                        } else {
                            Text(state.updater.isChecking ? "Checking…" : "Up to date (v\(UpdateService.currentVersion))")
                                .font(.system(size: 12))
                                .foregroundStyle(pal.dim.swiftUI)
                            Spacer()
                            Button("Check now") {
                                state.updater.checkNow()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(pal.accent.swiftUI)
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pal.dim.swiftUI)
            VStack(spacing: 8) {
                content()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.card.swiftUI))
        }
    }

    private func toggleRow(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(pal.text.swiftUI)
            Spacer()
            SmoothToggle(isOn: isOn, palette: pal, animation: state.motion.feedbackAnimation)
        }
    }

    private func pickerRow<T: RawRepresentable & CaseIterable & Hashable>(_ label: String, selection: Binding<T>) -> some View where T.RawValue == String, T.AllCases: RandomAccessCollection {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(pal.text.swiftUI)
            Spacer()
            HStack(spacing: 3) {
                ForEach(Array(T.allCases), id: \.self) { option in
                    let active = selection.wrappedValue == option
                    Button {
                        selection.wrappedValue = option
                    } label: {
                        Text(option.rawValue.capitalized)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? pal.onAccent.swiftUI : pal.dim.swiftUI)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? pal.accent.swiftUI : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(pal.well.swiftUI))
        }
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(pal.text.swiftUI)
            Spacer()
            Text(keys)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(pal.dim.swiftUI)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(pal.well.swiftUI))
        }
    }
}

/// Pure SwiftUI toggle switch (avoids AppKit NSSwitch thumb glitches inside borderless NSPanels).
private struct SmoothToggle: View {
    @Binding var isOn: Bool
    let palette: SmoothPalette
    let animation: Animation?

    var body: some View {
        Button {
            withAnimation(animation ?? .easeOut(duration: 0.16)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? palette.accent.swiftUI : palette.track.swiftUI)
                    .frame(width: 36, height: 20)
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.rim.alpha(0.22).swiftUI, lineWidth: 0.6)
                    )

                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: Color.black.opacity(0.22), radius: 2, x: 0, y: 1)
                    .padding(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
