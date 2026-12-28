import AppKit
import SmoothCore
import SwiftUI

/// Headless SwiftUI screenshot renderer (`Smooth --render-previews <dir>`)
/// producing real Retina PNG previews of the actual SmoothMac SwiftUI views.
@MainActor
enum PreviewRenderer {
    static func renderAll(to directoryPath: String) {
        _ = NSApplication.shared
        GlassRenderContext.useSwiftUIBackdrop = true

        let outDir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let darkState = makeSampleState(dark: true)
        render(
            view: DarkOverviewCanvas(state: darkState),
            size: CGSize(width: 1440, height: 860),
            to: outDir.appendingPathComponent("macos-dark-overview.png")
        )

        let lightState = makeSampleState(dark: false)
        render(
            view: LightOverviewCanvas(state: lightState),
            size: CGSize(width: 1440, height: 860),
            to: outDir.appendingPathComponent("macos-light-overview.png")
        )

        let clipState = makeSampleState(dark: true)
        clipState.clipboard.recentScreenshot = clipState.clipboard.items.first(where: { $0.kind == .image })
        render(
            view: ClipboardOverviewCanvas(state: clipState),
            size: CGSize(width: 1240, height: 700),
            to: outDir.appendingPathComponent("macos-clipboard.png")
        )

        print("Rendered screenshots into \(outDir.path)")
    }

    private static func render<V: View>(view: V, size: CGSize, to url: URL) {
        let wrapped = view
            .frame(width: size.width, height: size.height)
            .clipped()
        let renderer = ImageRenderer(content: wrapped)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            fputs("Warning: failed to render \(url.lastPathComponent)\n", stderr)
            return
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url, options: .atomic)
    }

    private static func makeSampleState(dark: Bool) -> SmoothAppState {
        let state = SmoothAppState()
        state.config.userName = "Irfan"
        state.config.theme = dark ? .dark : .light
        state.config.glass = .live
        state.config.followWallpaperAccent = false
        state.config.customAccentHex = dark ? "#8b7cf6" : "#6c5ce7"
        state.config.enabledIslands = [.cpu, .memory, .status, .pill, .apps, .ai, .disk]

        // Realistic MacBook stats
        var stats = SystemStats()
        stats.cpuUsage = 0.34
        stats.cpuHistory = [
            0.18, 0.22, 0.27, 0.25, 0.31, 0.39, 0.44, 0.36, 0.29, 0.33,
            0.38, 0.46, 0.42, 0.35, 0.30, 0.28, 0.34, 0.41, 0.37, 0.34
        ]
        stats.memoryTotalBytes = 24 * 1_073_741_824
        stats.memoryUsedBytes = UInt64(14.8 * 1_073_741_824)
        stats.disks = [
            DiskStats(name: "Macintosh HD", mountPoint: "/", freeBytes: 296 * 1_073_741_824, totalBytes: 512 * 1_073_741_824)
        ]
        var bat = BatteryStats()
        bat.hasBattery = true
        bat.percentage = 84
        bat.isCharging = false
        bat.isPluggedIn = false
        bat.minutesRemaining = 372
        stats.battery = bat
        state.monitor.stats = stats

        // Real macOS system app icons
        let sampleApps: [(String, String, String, Bool, Bool)] = [
            ("com.apple.finder", "Finder", "/System/Library/CoreServices/Finder.app", true, false),
            ("com.apple.Safari", "Safari", "/Applications/Safari.app", true, true),
            ("com.apple.Terminal", "Terminal", "/System/Applications/Utilities/Terminal.app", true, false),
            ("com.apple.Notes", "Notes", "/System/Applications/Notes.app", true, false),
            ("com.apple.Music", "Music", "/System/Applications/Music.app", false, false),
            ("com.apple.systempreferences", "Settings", "/System/Applications/System Settings.app", false, false)
        ]
        state.apps.apps = sampleApps.map { bid, name, path, running, active in
            let url = FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
            return DockAppItem(id: bid, name: name, bundleURL: url, isRunning: running, isActive: active, isPinned: true, pid: running ? 100 : nil)
        }

        // Connectivity & audio
        state.audio.wifiConnected = true
        state.audio.wifiName = "Unifi-5G"
        state.audio.bluetoothPoweredOn = true
        state.audio.outputDeviceName = "AirPods Pro"
        state.audio.volume = 0.64
        state.audio.brightness = 0.78
        state.audio.isDarkMode = dark

        // Media Now Playing
        state.media.nowPlaying = NowPlayingInfo(
            appName: "Spotify",
            title: "Northern Lights",
            artist: "The Quiet Hours",
            isPlaying: true,
            positionSeconds: 83,
            durationSeconds: 214
        )

        // Weather (Kuala Lumpur)
        state.weather.forecast = WeatherForecast(
            city: "Kuala Lumpur",
            temperatureC: 29,
            feelsLikeC: 32,
            windKmh: 11,
            humidity: 68,
            weatherCode: 2,
            isDay: true,
            daily: [
                .init(dayName: "Today", minC: 24, maxC: 32, weatherCode: 2),
                .init(dayName: "Tuesday", minC: 24, maxC: 31, weatherCode: 80),
                .init(dayName: "Wednesday", minC: 23, maxC: 32, weatherCode: 1),
                .init(dayName: "Thursday", minC: 24, maxC: 33, weatherCode: 0),
                .init(dayName: "Friday", minC: 24, maxC: 31, weatherCode: 61)
            ]
        )

        // AI Plan Limits
        let now = Int64(state.now.timeIntervalSince1970)
        state.aiUsage.plans = [
            AIPlan(
                id: "claude",
                name: "Claude",
                maker: "Claude",
                windows: [
                    AIWindow(label: "", used: 28, resetsAt: now + 9_400, lengthSeconds: 18_000),
                    AIWindow(label: "", used: 16, resetsAt: now + 380_000, lengthSeconds: 7 * 86_400)
                ],
                seen: now
            ),
            AIPlan(
                id: "codex",
                name: "Codex",
                maker: "Codex",
                windows: [
                    AIWindow(label: "", used: 42, resetsAt: now + 11_200, lengthSeconds: 18_000),
                    AIWindow(label: "", used: 19, resetsAt: now + 420_000, lengthSeconds: 7 * 86_400)
                ],
                seen: now
            ),
            AIPlan(
                id: "cursor_work",
                name: "Cursor",
                maker: "Cursor",
                windows: [
                    AIWindow(label: "", used: 68, resetsAt: now + 12 * 86_400, lengthSeconds: 30 * 86_400)
                ],
                seen: now,
                spare: 2
            )
        ]

        // Sample Clipboard Stash + synthetic screenshot PNG
        let shotURL = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-preview-shot.png")
        generateSampleScreenshot(to: shotURL)

        state.clipboard.items = [
            StashItem(kind: .text, title: "482 913 — Verification code", text: "Your login code is 482 913", isPinned: true, createdAt: Date().addingTimeInterval(-30)),
            StashItem(kind: .link, title: "github.com/IrfanNG/smooth", text: "https://github.com/IrfanNG/smooth", isPinned: false, createdAt: Date().addingTimeInterval(-95)),
            StashItem(kind: .color, title: "#8b7cf6", text: "#8b7cf6", hexColor: "#8b7cf6", isPinned: false, createdAt: Date().addingTimeInterval(-240)),
            StashItem(kind: .text, title: "swift build -c release --arch arm64 --arch x86_64", text: "swift build -c release --arch arm64 --arch x86_64", isPinned: false, createdAt: Date().addingTimeInterval(-420)),
            StashItem(kind: .image, title: "Screenshot", imagePath: shotURL.path, imageWidth: 2880, imageHeight: 1800, isPinned: false, isScreenshot: true, createdAt: Date().addingTimeInterval(-600))
        ]

        // Todos & Events
        state.todos = [
            TodoItem(title: "Test Smooth.app on MacBook", isDone: false),
            TodoItem(title: "Build Phase 2 Spotlight Launcher", isDone: false),
            TodoItem(title: "Fork fursonek/smooth", isDone: true)
        ]
        let todayKey = CalendarEventItem.dayKey(for: state.now)
        state.events = [
            CalendarEventItem(title: "Design review", dayKey: todayKey, minutesFromMidnight: 15 * 60),
            CalendarEventItem(title: "Deploy Smooth macOS v0.6", dayKey: todayKey, minutesFromMidnight: 17 * 60 + 30)
        ]

        return state
    }

    private static func generateSampleScreenshot(to url: URL) {
        let view = ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.09, blue: 0.16), Color(red: 0.22, green: 0.14, blue: 0.42)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 0.45, green: 0.78, blue: 1.0), Color(red: 0.42, green: 0.22, blue: 0.92), .clear],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: 120
                    )
                )
                .frame(width: 170, height: 170)
        }
        .frame(width: 320, height: 200)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        if let cg = renderer.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url, options: .atomic)
            }
        }
    }
}

// MARK: - Wallpapers & Composite Canvases

private struct DarkWallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.22, blue: 0.72),
                    Color(red: 0.30, green: 0.15, blue: 0.56),
                    Color(red: 0.12, green: 0.11, blue: 0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Color(red: 0.96, green: 0.54, blue: 0.40).opacity(0.82),
                    Color(red: 0.86, green: 0.36, blue: 0.52).opacity(0.32),
                    .clear
                ],
                center: UnitPoint(x: 0.84, y: 0.46),
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [
                    Color(red: 0.28, green: 0.48, blue: 1.0).opacity(0.75),
                    Color(red: 0.22, green: 0.34, blue: 0.92).opacity(0.25),
                    .clear
                ],
                center: UnitPoint(x: 0.16, y: 0.62),
                startRadius: 20,
                endRadius: 560
            )
            RadialGradient(
                colors: [
                    Color(red: 0.78, green: 0.28, blue: 0.74).opacity(0.55),
                    .clear
                ],
                center: UnitPoint(x: 0.54, y: 0.22),
                startRadius: 10,
                endRadius: 420
            )
        }
    }
}

private struct LightWallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.99, green: 0.85, blue: 0.78),
                    Color(red: 0.86, green: 0.89, blue: 0.99),
                    Color(red: 0.98, green: 0.81, blue: 0.89)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Color(red: 0.68, green: 0.84, blue: 1.0).opacity(0.72),
                    .clear
                ],
                center: UnitPoint(x: 0.20, y: 0.70),
                startRadius: 20,
                endRadius: 540
            )
            RadialGradient(
                colors: [
                    Color(red: 1.0, green: 0.74, blue: 0.78).opacity(0.68),
                    .clear
                ],
                center: UnitPoint(x: 0.82, y: 0.32),
                startRadius: 20,
                endRadius: 520
            )
        }
    }
}

private struct DarkOverviewCanvas: View {
    @ObservedObject var state: SmoothAppState

    var body: some View {
        ZStack {
            DarkWallpaper()
            VStack(spacing: 0) {
                Spacer()
                HStack(alignment: .bottom, spacing: 26) {
                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        QuickSettingsView(state: state)
                    }
                    .frame(width: 340, height: 455)

                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        HomePanelView(state: state)
                    }
                    .frame(width: 420, height: 590)

                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        AILimitsView(state: state)
                    }
                    .frame(width: 380, height: 430)
                }
                .padding(.bottom, 34)

                FloatingBarView(state: state)
                    .padding(.bottom, 16)
            }
        }
    }
}

private struct LightOverviewCanvas: View {
    @ObservedObject var state: SmoothAppState

    var body: some View {
        ZStack {
            LightWallpaper()
            VStack(spacing: 0) {
                Spacer()
                HStack(alignment: .bottom, spacing: 26) {
                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        WeatherWidgetView(state: state)
                    }
                    .frame(width: 350, height: 340)

                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        HomePanelView(state: state)
                    }
                    .frame(width: 420, height: 590)

                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        QuickSettingsView(state: state)
                    }
                    .frame(width: 340, height: 455)
                }
                .padding(.bottom, 34)

                FloatingBarView(state: state)
                    .padding(.bottom, 16)
            }
        }
    }
}

private struct ClipboardOverviewCanvas: View {
    @ObservedObject var state: SmoothAppState

    var body: some View {
        ZStack {
            DarkWallpaper()
            HStack(alignment: .center, spacing: 42) {
                GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                    ClipboardPanelView(state: state)
                }
                .frame(width: 700, height: 490)

                VStack(spacing: 28) {
                    DynamicPillView(state: state)

                    GlassContainer(palette: state.palette, glassStyle: .live, cornerRadius: 22) {
                        CPUWidgetView(state: state)
                    }
                    .frame(width: 330, height: 245)
                }
            }
        }
    }
}
