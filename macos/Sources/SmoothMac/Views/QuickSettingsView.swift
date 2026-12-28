import AppKit
import SmoothCore
import SwiftUI

struct QuickSettingsView: View {
    @ObservedObject var state: SmoothAppState

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        VStack(spacing: 12) {
            topCardsGrid
            slidersSection
            actionTilesGrid
            Spacer(minLength: 2)
            bottomFooter
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2x2 Connectivity & Status Cards

    private var topCardsGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                statusCard(
                    icon: state.audio.wifiConnected ? "wifi" : "wifi.slash",
                    title: "Wi-Fi",
                    subtitle: state.audio.wifiName,
                    active: state.audio.wifiConnected
                ) {
                    state.audio.openSystemSettings("x-apple.systempreferences:com.apple.wifi-settings-extension")
                }

                statusCard(
                    icon: "dot.radiowaves.left.and.right",
                    title: "Bluetooth",
                    subtitle: state.audio.bluetoothPoweredOn ? "On" : "Off",
                    active: state.audio.bluetoothPoweredOn
                ) {
                    state.audio.openSystemSettings("x-apple.systempreferences:com.apple.BluetoothSettings")
                }
            }

            HStack(spacing: 10) {
                statusCard(
                    icon: state.audio.isMuted ? "speaker.slash.fill" : "headphones",
                    title: "Sound",
                    subtitle: state.audio.outputDeviceName,
                    active: !state.audio.isMuted
                ) {
                    state.audio.openSystemSettings("x-apple.systempreferences:com.apple.Sound-Settings.extension")
                }

                statusCard(
                    icon: state.monitor.stats.battery.isCharging ? "bolt.fill" : "battery.100",
                    title: "Power",
                    subtitle: state.monitor.stats.battery.hasBattery
                        ? "\(state.monitor.stats.battery.percentage)% · \(state.monitor.stats.battery.isPluggedIn ? "Plugged in" : "Battery")"
                        : "AC Power",
                    active: state.monitor.stats.battery.isCharging
                ) {
                    state.audio.openSystemSettings("x-apple.systempreferences:com.apple.Battery-Settings.extension")
                }
            }
        }
    }

    private func statusCard(
        icon: String,
        title: String,
        subtitle: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(active ? pal.accent.swiftUI : pal.well.swiftUI)
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(active ? pal.onAccent.swiftUI : pal.dim.swiftUI)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(pal.dim.swiftUI)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(pal.faint.swiftUI)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Brightness & Volume Sliders

    private var slidersSection: some View {
        VStack(spacing: 10) {
            SmoothPillSlider(
                value: Binding(
                    get: { state.audio.brightness },
                    set: { state.audio.setBrightness($0) }
                ),
                icon: "sun.max.fill",
                palette: pal
            )

            SmoothPillSlider(
                value: Binding(
                    get: { state.audio.isMuted ? 0 : state.audio.volume },
                    set: { state.audio.setVolume($0, showHUD: false) }
                ),
                icon: state.audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                palette: pal
            )
        }
    }

    // MARK: - 4x2 Quick Action Tiles

    private var actionTilesGrid: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                quickTile(
                    icon: "bell.slash.fill",
                    title: "Quiet",
                    active: state.isQuietMode
                ) {
                    state.isQuietMode.toggle()
                }

                quickTile(
                    icon: "scope",
                    title: "Focus",
                    active: state.timerState.isFocusMode && state.timerState.isRunning
                ) {
                    if state.timerState.isRunning {
                        state.stopTimer()
                    } else {
                        state.startTimer(minutes: 25, focus: true)
                    }
                }

                quickTile(
                    icon: state.isDarkPalette ? "moon.fill" : "sun.max.fill",
                    title: state.isDarkPalette ? "Dark" : "Light",
                    active: state.isDarkPalette
                ) {
                    state.audio.toggleSystemDarkMode()
                }

                quickTile(
                    icon: "camera.viewfinder",
                    title: "Shot",
                    active: false
                ) {
                    state.closePanel()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        state.audio.takeInteractiveScreenshot()
                    }
                }
            }

            HStack(spacing: 9) {
                quickTile(
                    icon: "eyedropper",
                    title: "Colour",
                    active: false
                ) {
                    state.closePanel()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        state.audio.pickColor { picked in
                            Task { @MainActor in
                                state.clipboard.addColorFromPicker(picked)
                            }
                        }
                    }
                }

                quickTile(
                    icon: "display",
                    title: "Display",
                    active: false
                ) {
                    state.audio.openSystemSettings("x-apple.systempreferences:com.apple.Displays-Settings.extension")
                }

                quickTile(
                    icon: "doc.on.clipboard",
                    title: "Stash",
                    active: false
                ) {
                    state.togglePanel(.clipboard)
                }

                quickTile(
                    icon: "sparkles",
                    title: "AI",
                    active: false
                ) {
                    state.togglePanel(.aiLimits)
                }
            }
        }
    }

    private func quickTile(icon: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(active ? pal.onAccent.swiftUI : pal.text.swiftUI)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(active ? pal.onAccent.swiftUI : pal.dim.swiftUI)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? pal.accent.swiftUI : pal.card.swiftUI)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Footer

    private var bottomFooter: some View {
        HStack {
            if state.monitor.stats.battery.hasBattery {
                HStack(spacing: 6) {
                    Image(systemName: state.monitor.stats.battery.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 12.5))
                        .foregroundStyle(pal.dim.swiftUI)
                    Text("\(state.monitor.stats.battery.percentage)%")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                    if let rem = state.monitor.stats.battery.formattedRemaining {
                        Text("· \(rem)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                }
            } else {
                Text("macOS")
                    .font(.system(size: 11.5))
                    .foregroundStyle(pal.dim.swiftUI)
            }

            Spacer()

            HStack(spacing: 8) {
                footerIcon("lock.fill", help: "Sleep Display") {
                    state.closePanel()
                    state.audio.lockScreen()
                }
                footerIcon("gearshape.fill", help: "Smooth Settings") {
                    state.togglePanel(.settings)
                }
            }
        }
        .padding(.top, 4)
    }

    private func footerIcon(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5))
                .foregroundStyle(pal.dim.swiftUI)
                .frame(width: 28, height: 28)
                .background(Circle().fill(pal.card.swiftUI))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
