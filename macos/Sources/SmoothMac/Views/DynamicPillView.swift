import AppKit
import SmoothCore
import SwiftUI

/// Smooth's center Dynamic Pill:
/// morphs smoothly between Screenshot preview, OTP Login Code, Volume HUD,
/// AI Quota Alert, Rex Terminal Agent Status/Alerts, Update Notification,
/// Running Timer, Now Playing + live sound wave, and Home trigger.
struct DynamicPillView: View {
    @ObservedObject var state: SmoothAppState
    @State private var isHovered = false

    private var pal: SmoothPalette { state.palette }

    private var isToastAlert: Bool {
        state.rex.activeAlert != nil || state.aiUsage.quotaAlert != nil
    }

    var body: some View {
        Button {
            handlePillClick()
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: isToastAlert ? 20 : 23,
                isHovered: isHovered || state.activePanel == .home || isToastAlert
            ) {
                pillContent
                    .padding(.horizontal, isToastAlert ? 16 : 14)
                    .frame(height: isToastAlert ? 58 : 46)
                    .contentShape(Capsule())
            }
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .animation(state.motion.panelAnimation, value: isToastAlert)
            .animation(state.motion.followAnimation, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Open Home Panel (⌥H)") { state.togglePanel(.home) }
            Button("Open Launcher (⌥Space)") { state.togglePanel(.launcher) }
            Button("Rex Terminal Agents") { state.togglePanel(.rexAgents) }
            Button("AI Plan Limits") { state.togglePanel(.aiLimits) }
            Button("Clipboard Stash (⌥V)") { state.togglePanel(.clipboard) }
            Button("Quick Settings (⌥A)") { state.togglePanel(.quickSettings) }
            Divider()
            Button("Settings…") { state.togglePanel(.settings) }
        }
    }

    private func handlePillClick() {
        if state.clipboard.detectedOTPCode != nil {
            state.clipboard.copyDetectedOTP()
        } else if state.clipboard.recentScreenshot != nil {
            state.togglePanel(.clipboard)
        } else if state.aiUsage.quotaAlert != nil {
            state.aiUsage.dismissAlert()
            state.togglePanel(.aiLimits)
        } else if let rexAlert = state.rex.activeAlert {
            state.rex.focusRex(blockID: rexAlert.blockID)
        } else if !state.rex.attentionBlocks.isEmpty, let first = state.rex.attentionBlocks.first {
            state.rex.focusRex(blockID: first.id)
        } else if !state.rex.workingBlocks.isEmpty {
            state.togglePanel(.rexAgents)
        } else if state.updater.availableRelease != nil {
            state.updater.openDownload()
        } else {
            state.togglePanel(.home)
        }
    }

    @ViewBuilder
    private var pillContent: some View {
        if let shot = state.clipboard.recentScreenshot {
            HStack(spacing: 10) {
                if let path = shot.imagePath, let img = NSImage(contentsOfFile: path) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 34, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Image(systemName: "photo.fill")
                        .foregroundStyle(pal.accent.swiftUI)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Screenshot")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                    Text("Click to view & copy")
                        .font(.system(size: 10))
                        .foregroundStyle(pal.dim.swiftUI)
                }
            }
        } else if let otp = state.clipboard.detectedOTPCode {
            HStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.accent.swiftUI)
                Text(formatOTP(otp))
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(pal.text.swiftUI)
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(pal.dim.swiftUI)
            }
        } else if state.audio.recentVolumeHUD {
            HStack(spacing: 8) {
                Image(systemName: state.audio.isMuted || state.audio.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(pal.accent.swiftUI)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(pal.track.swiftUI)
                        .frame(width: 74, height: 5)
                    Capsule()
                        .fill(pal.accent.swiftUI)
                        .frame(width: 74 * CGFloat(state.audio.isMuted ? 0 : state.audio.volume), height: 5)
                }
                Text("\(Int((state.audio.isMuted ? 0 : state.audio.volume * 100).rounded()))%")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(pal.text.swiftUI)
                    .monospacedDigit()
            }
        } else if let quotaMsg = state.aiUsage.quotaAlert {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.warn.swiftUI)
                Text(quotaMsg)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                    .lineLimit(1)
            }
        } else if let rexAlert = state.rex.activeAlert {
            let statusColor: Color = rexAlert.phase == .done
                ? pal.good.swiftUI
                : (rexAlert.phase == .failed ? pal.bad.swiftUI : pal.warn.swiftUI)
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(statusColor.opacity(0.18))
                        .frame(width: 32, height: 32)
                    Image(systemName: rexAlert.phase == .done ? "checkmark.circle.fill" : (rexAlert.phase == .failed ? "exclamationmark.triangle.fill" : "bell.badge.fill"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(statusColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Rex Terminal")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(statusColor)
                        Text("· \(rexAlert.title)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(pal.text.swiftUI)
                            .lineLimit(1)
                    }
                    Text(rexAlert.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(pal.dim.swiftUI)
                        .lineLimit(1)
                }
                .frame(maxWidth: 230, alignment: .leading)

                Button {
                    state.rex.dismissAlert()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(pal.faint.swiftUI)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(pal.well.swiftUI))
                }
                .buttonStyle(.plain)
            }
        } else if let attention = state.rex.attentionBlocks.first {
            HStack(spacing: 8) {
                Circle()
                    .fill(attention.phase == .failed ? pal.bad.swiftUI : pal.warn.swiftUI)
                    .frame(width: 8, height: 8)
                Text("Rex · \(attention.title)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                    .lineLimit(1)
                Text(attention.phase.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(pal.warn.swiftUI)
            }
        } else if !state.rex.workingBlocks.isEmpty {
            let count = state.rex.workingBlocks.count
            HStack(spacing: 8) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(pal.accent.swiftUI)
                Text(count == 1 ? state.rex.workingBlocks[0].title : "Rex · \(count) agents working")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                    .lineLimit(1)
            }
        } else if state.timerState.isRunning || state.timerState.remainingSeconds > 0 {
            HStack(spacing: 8) {
                SmoothRingGauge(
                    progress: state.timerState.progress,
                    color: pal.accent.swiftUI,
                    trackColor: pal.track.swiftUI,
                    lineWidth: 2.5,
                    size: 20
                )
                Text(state.timerState.isFocusMode ? "Focus" : "Timer")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(pal.dim.swiftUI)
                Text(state.timerState.formattedRemaining)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(pal.text.swiftUI)
                    .monospacedDigit()
            }
        } else if let track = state.media.nowPlaying {
            HStack(spacing: 9) {
                AudioWaveBars(isPlaying: track.isPlaying, color: pal.accent.swiftUI)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.text.swiftUI)
                        .lineLimit(1)
                        .frame(maxWidth: 140, alignment: .leading)
                    if !track.artist.isEmpty {
                        Text(track.artist)
                            .font(.system(size: 10))
                            .foregroundStyle(pal.dim.swiftUI)
                            .lineLimit(1)
                            .frame(maxWidth: 140, alignment: .leading)
                    }
                }
            }
        } else if let rel = state.updater.availableRelease {
            HStack(spacing: 7) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(pal.accent.swiftUI)
                Text("Smooth \(rel.version) available")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
            }
        } else {
            HStack(spacing: 8) {
                Circle()
                    .fill(pal.accent.swiftUI)
                    .frame(width: 8, height: 8)
                Text(greetingShort)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pal.text.swiftUI)
                Image(systemName: "chevron.up")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(pal.dim.swiftUI)
                    .rotationEffect(.degrees(state.activePanel == .home ? 180 : 0))
                    .animation(state.motion.feedbackAnimation, value: state.activePanel)
            }
        }
    }

    private var greetingShort: String {
        if !state.todos.filter({ !$0.isDone }).isEmpty {
            let count = state.todos.filter { !$0.isDone }.count
            return "\(count) to do"
        }
        return "Smooth"
    }

    private func formatOTP(_ code: String) -> String {
        if code.count == 6 && code.allSatisfy(\.isNumber) {
            return "\(code.prefix(3)) \(code.suffix(3))"
        }
        return code
    }
}

struct AudioWaveBars: View {
    let isPlaying: Bool
    let color: Color
    @State private var animate = false

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<4, id: \.self) { idx in
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: barHeight(for: idx))
                    .animation(
                        isPlaying
                            ? .easeInOut(duration: 0.42 + Double(idx) * 0.11).repeatForever(autoreverses: true)
                            : .easeOut(duration: 0.2),
                        value: animate
                    )
            }
        }
        .frame(height: 16)
        .onAppear { animate = isPlaying }
        .onChange(of: isPlaying) { _, newValue in
            animate = newValue
        }
    }

    private func barHeight(for index: Int) -> CGFloat {
        guard isPlaying else { return 5 }
        let lows: [CGFloat] = [5, 8, 4, 7]
        let highs: [CGFloat] = [14, 11, 16, 12]
        return animate ? highs[index] : lows[index]
    }
}
