import AppKit
import SmoothCore
import SwiftUI

struct VisualEffectBackdrop: NSViewRepresentable {
    let dark: Bool
    let material: NSVisualEffectView.Material

    init(dark: Bool, material: NSVisualEffectView.Material? = nil) {
        self.dark = dark
        self.material = material ?? (dark ? .hudWindow : .popover)
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = material
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }
}

@MainActor
enum GlassRenderContext {
    static var useSwiftUIBackdrop: Bool = false
}

/// Smooth's signature frosted glass island / panel surface:
/// macOS backdrop blur + wallpaper-derived tint gradient + 1px luminous rim + soft shadow.
struct GlassContainer<Content: View>: View {
    let palette: SmoothPalette
    let glassStyle: GlassStyle
    let cornerRadius: CGFloat
    var isHovered: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(backdropLayer)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovered ? palette.rim.alpha(min(palette.rim.a + 0.14, 0.9)).swiftUI : palette.rim.swiftUI,
                        lineWidth: 1.0
                    )
            )
            .shadow(
                color: Color.black.opacity(palette.dark ? 0.38 : 0.14),
                radius: isHovered ? 16 : 12,
                x: 0,
                y: isHovered ? 6 : 4
            )
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch glassStyle {
        case .live, .wallpaper:
            ZStack {
                if GlassRenderContext.useSwiftUIBackdrop {
                    // Pure CoreGraphics frosted-glass approximation for headless snapshot rendering
                    // (avoids Metal MTLLoader crash on virtualized CI runners without a GPU).
                    LinearGradient(
                        colors: [
                            palette.tintTop.alpha(min(palette.tintTop.a + 0.14, 0.94)).swiftUI,
                            palette.tintBottom.alpha(min(palette.tintBottom.a + 0.14, 0.96)).swiftUI
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    LinearGradient(
                        colors: [
                            Color.white.opacity(palette.dark ? 0.08 : 0.35),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                } else {
                    VisualEffectBackdrop(dark: palette.dark)
                    LinearGradient(
                        colors: [palette.tintTop.swiftUI, palette.tintBottom.swiftUI],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        case .solid:
            palette.solid.swiftUI
        }
    }
}

/// Small circular progress ring used in Memory, Disk, and AI Limits islands.
struct SmoothRingGauge: View {
    let progress: Double // 0...1
    let color: Color
    let trackColor: Color
    var lineWidth: CGFloat = 2.6
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0.02), 1.0)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// Mini live sparkline chart for the CPU island and widget.
struct SmoothSparkline: View {
    let samples: [Double]
    let color: Color
    var fill: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = samples.isEmpty ? [0.0, 0.0] : samples
            let step = pts.count > 1 ? w / CGFloat(pts.count - 1) : w

            ZStack {
                if fill {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h))
                        for (idx, val) in pts.enumerated() {
                            let x = CGFloat(idx) * step
                            let y = h - CGFloat(min(max(val, 0.0), 1.0)) * (h - 2) - 1
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.32), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }

                Path { p in
                    for (idx, val) in pts.enumerated() {
                        let x = CGFloat(idx) * step
                        let y = h - CGFloat(min(max(val, 0.0), 1.0)) * (h - 2) - 1
                        if idx == 0 {
                            p.move(to: CGPoint(x: x, y: y))
                        } else {
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Smooth's thick rounded pill slider used for Volume & Brightness in Quick Settings.
struct SmoothPillSlider: View {
    @Binding var value: Double
    let icon: String
    let palette: SmoothPalette
    var onEditingEnd: (() -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(36, width * CGFloat(min(max(value, 0), 1)))

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.track.swiftUI)

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.accent.swiftUI)
                    .frame(width: fillWidth)

                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.onAccent.swiftUI)
                        .padding(.leading, 12)
                    Spacer()
                    Text("\(Int((value * 100).rounded()))%")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.dim.swiftUI)
                        .padding(.trailing, 12)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let ratio = Double(gesture.location.x / width)
                        value = min(max(ratio, 0.0), 1.0)
                    }
                    .onEnded { _ in
                        onEditingEnd?()
                    }
            )
        }
        .frame(height: 34)
    }
}
