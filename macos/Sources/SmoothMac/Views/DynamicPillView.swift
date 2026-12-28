import AppKit
import SmoothCore
import SwiftUI

/// Smooth's center Dynamic Pill:
/// morphs smoothly between Screenshot preview, OTP Login Code, Running Timer,
/// Volume HUD, Now Playing + live sound wave, and Home trigger.
struct DynamicPillView: View {
    @ObservedObject var state: SmoothAppState
    @State private var isHovered = false
    @State private var wavePhase: Double = 0

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        Button {
            handlePillClick()
        } label: {
            GlassContainer(
                palette: pal,
                glassStyle: state.config.glass,
                cornerRadius: 23,
                isHovered: isHovered || state.activePanel == .home
            ) {
                pillContent
                    .padding(.horizontal, 14)
                    .frame(height: 46)
            }
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .animation(state.motion.followAnimation, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Open Home Panel") { state.togglePanel(.home) }
            Button("Open Clipboard (⌥V)") { state.togglePanel(.clipboard) }
            Button("Open Quick Settings (⌥A)") { state.togglePanel(.quickSettings) }
            Divider()
            Button("Settings…") { state.togglePanel(.settings) }
        }
    }

    private func handlePillClick() {
        if state.clipboard.detectedOTPCode != nil {
            state.clipboard.copyDetectedOTP()
        } else if state.clipboard.recentScreenshot != nil {
            state.togglePanel(.clipboard)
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
