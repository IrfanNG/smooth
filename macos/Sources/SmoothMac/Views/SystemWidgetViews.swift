import AppKit
import SmoothCore
import SwiftUI

struct CPUWidgetView: View {
    @ObservedObject var state: SmoothAppState
    private var pal: SmoothPalette { state.palette }

    var body: some View {
        let cpu = state.monitor.stats.cpuUsage
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Processor")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                Spacer()
                Text("\(ProcessInfo.processInfo.processorCount) cores")
                    .font(.system(size: 12))
                    .foregroundStyle(pal.dim.swiftUI)
            }

            HStack(spacing: 14) {
                Text("\(Int((cpu * 100).rounded()))%")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(pal.text.swiftUI)
                    .monospacedDigit()
                    .frame(width: 78, alignment: .leading)

                SmoothSparkline(
                    samples: state.monitor.stats.cpuHistory,
                    color: pal.loadColor(for: cpu).swiftUI,
                    fill: true
                )
                .frame(height: 62)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))

            Spacer()

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                state.closePanel()
            } label: {
                Text("Open Activity Monitor")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pal.text.swiftUI)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.card.swiftUI))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
    }
}

struct MemoryWidgetView: View {
    @ObservedObject var state: SmoothAppState
    private var pal: SmoothPalette { state.palette }

    var body: some View {
        let stats = state.monitor.stats
        let ratio = stats.memoryUsedFraction

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Memory")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                Spacer()
                Text("\(ByteFormatting.short(stats.memoryUsedBytes)) / \(ByteFormatting.short(stats.memoryTotalBytes))")
                    .font(.system(size: 12))
                    .foregroundStyle(pal.dim.swiftUI)
            }

            HStack(spacing: 16) {
                SmoothRingGauge(
                    progress: ratio,
                    color: pal.loadColor(for: ratio).swiftUI,
                    trackColor: pal.loadTrack(for: ratio).swiftUI,
                    lineWidth: 6.5,
                    size: 56
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int((ratio * 100).rounded()))%")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(pal.text.swiftUI)
                        .monospacedDigit()
                    Text("in use")
                        .font(.system(size: 12))
                        .foregroundStyle(pal.dim.swiftUI)
                }
                Spacer()
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))

            Spacer()

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                state.closePanel()
            } label: {
                Text("Open Activity Monitor")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pal.text.swiftUI)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.card.swiftUI))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
    }
}

struct DiskWidgetView: View {
    @ObservedObject var state: SmoothAppState
    private var pal: SmoothPalette { state.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Storage")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)

            ForEach(state.monitor.stats.disks) { disk in
                let used = disk.usedFraction
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(disk.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(pal.text.swiftUI)
                        Spacer()
                        Text("\(ByteFormatting.short(disk.freeBytes)) free")
                            .font(.system(size: 12))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(pal.track.swiftUI).frame(height: 7)
                            Capsule()
                                .fill(pal.loadColor(for: used).swiftUI)
                                .frame(width: max(8, geo.size.width * CGFloat(used)), height: 7)
                        }
                    }
                    .frame(height: 7)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.card.swiftUI))
                .onTapGesture {
                    NSWorkspace.shared.open(URL(fileURLWithPath: disk.mountPoint))
                }
            }

            Spacer()

            Button {
                state.audio.openSystemSettings("x-apple.systempreferences:com.apple.settings.Storage")
                state.closePanel()
            } label: {
                Text("Manage Storage")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(pal.text.swiftUI)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.card.swiftUI))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
    }
}

struct WeatherWidgetView: View {
    @ObservedObject var state: SmoothAppState
    private var pal: SmoothPalette { state.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let w = state.weather.forecast {
                HStack(alignment: .top) {
                    HStack(spacing: 10) {
                        Image(systemName: w.symbolName)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 32))
                        Text(fmt(w.temperatureC))
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .foregroundStyle(pal.text.swiftUI)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(w.city)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(pal.text.swiftUI)
                        Text(w.conditionDescription)
                            .font(.system(size: 12))
                            .foregroundStyle(pal.dim.swiftUI)
                    }
                }

                HStack {
                    Text("Feels like \(fmt(w.feelsLikeC))")
                    Spacer()
                    Text("Wind \(Int(w.windKmh.rounded())) km/h")
                    Spacer()
                    Text("Humidity \(w.humidity)%")
                }
                .font(.system(size: 11.5))
                .foregroundStyle(pal.dim.swiftUI)

                Divider().overlay(pal.line.swiftUI)

                VStack(spacing: 8) {
                    ForEach(w.daily) { day in
                        HStack {
                            Text(day.dayName)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(pal.text.swiftUI)
                                .frame(width: 100, alignment: .leading)
                            Image(systemName: WeatherForecast.sfSymbol(for: day.weatherCode, isDay: true))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 14))
                                .frame(width: 28)
                            Spacer()
                            Text(fmt(day.minC))
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(pal.dim.swiftUI)
                                .frame(width: 34, alignment: .trailing)
                            Capsule()
                                .fill(LinearGradient(colors: [pal.accent.swiftUI, pal.warn.swiftUI], startPoint: .leading, endPoint: .trailing))
                                .frame(width: 54, height: 4)
                            Text(fmt(day.maxC))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(pal.text.swiftUI)
                                .frame(width: 34, alignment: .trailing)
                        }
                    }
                }
            } else {
                Text("Loading weather…")
                    .font(.system(size: 13))
                    .foregroundStyle(pal.dim.swiftUI)
            }
            Spacer()
        }
        .padding(18)
    }

    private func fmt(_ c: Double) -> String {
        if state.config.weather.useFahrenheit {
            return "\(Int((c * 9 / 5 + 32).rounded()))°"
        }
        return "\(Int(c.rounded()))°"
    }
}
