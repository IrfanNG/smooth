import SmoothCore
import SwiftUI

struct AILimitsView: View {
    @ObservedObject var state: SmoothAppState
    @State private var newSourceInput: String = ""
    @State private var agUsed5hInput: String = ""

    private var pal: SmoothPalette { state.palette }

    var body: some View {
        let now = Int64(state.now.timeIntervalSince1970)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AI Plan Limits")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                Spacer()
                Button {
                    state.togglePanel(.rexAgents)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "terminal.fill")
                            .font(.system(size: 10.5))
                        Text("Rex")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(pal.dim.swiftUI)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
                .help("Rex Terminal Agents")

                Button {
                    state.aiUsage.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pal.dim.swiftUI)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(pal.card.swiftUI))
                }
                .buttonStyle(.plain)
                .help("Refresh now")
            }

            if state.aiUsage.plans.isEmpty {
                emptyStateView
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(state.aiUsage.plans) { plan in
                            planCard(plan, now: now)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
            antigravityQuickSyncBar
            customSourceAdder
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var emptyStateView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No AI limits detected yet")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)
            Text("Smooth automatically reads local files left by:")
                .font(.system(size: 12))
                .foregroundStyle(pal.dim.swiftUI)
            VStack(alignment: .leading, spacing: 4) {
                sourceBullet("Antigravity (Google AI Pro)", "~/.gemini/antigravity* · Smooth/antigravity.json")
                sourceBullet("Claude Desktop", "~/Library/Application Support/Claude/plan-usage-history.json")
                sourceBullet("Claude Code", "~/Library/Application Support/Smooth/claude.json")
                sourceBullet("Codex CLI", "~/.codex/sessions/*.jsonl")
            }
            .padding(.top, 2)
            Text("Or sync your Antigravity /quota % or add a JSON/URL source below.")
                .font(.system(size: 11.5))
                .foregroundStyle(pal.faint.swiftUI)
                .padding(.top, 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))
    }

    private func sourceBullet(_ name: String, _ path: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(pal.accent.swiftUI).frame(width: 5, height: 5)
            Text(name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pal.text.swiftUI)
            Text(path)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(pal.dim.swiftUI)
                .lineLimit(1)
        }
    }

    private func planCard(_ plan: AIPlan, now: Int64) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(plan.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(pal.text.swiftUI)
                if plan.maker != plan.name {
                    Text(plan.maker)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(plan.id == "antigravity" ? pal.accent.swiftUI : pal.dim.swiftUI)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(pal.well.swiftUI))
                }
                Spacer()
                if plan.spare > 0 {
                    Text("\(plan.spare) resets")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(pal.accent.swiftUI)
                }
            }

            ForEach(plan.windows) { rawWin in
                let win = rawWin.current(now: now)
                let usedFrac = win.used / 100.0
                let shown = state.config.ai.shownRatio(usedFraction: usedFrac)
                let label = windowLabel(win)

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(pal.dim.swiftUI)
                        Spacer()
                        Text(state.config.ai.count == .left
                             ? "\(Int((shown * 100).rounded()))% left"
                             : "\(Int((shown * 100).rounded()))% used")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(pal.text.swiftUI)
                            .monospacedDigit()
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(pal.loadTrack(for: usedFrac).swiftUI)
                                .frame(height: 6)
                            Capsule()
                                .fill(pal.loadColor(for: usedFrac).swiftUI)
                                .frame(width: max(6, geo.size.width * CGFloat(shown)), height: 6)

                            if let elapsed = win.elapsedFraction(now: now) {
                                let markerX = state.config.ai.count == .left
                                    ? geo.size.width * CGFloat(1.0 - elapsed)
                                    : geo.size.width * CGFloat(elapsed)
                                Rectangle()
                                    .fill(pal.text.alpha(0.75).swiftUI)
                                    .frame(width: 1.5, height: 10)
                                    .offset(x: min(max(markerX, 0), geo.size.width - 2))
                            }
                        }
                    }
                    .frame(height: 10)

                    HStack {
                        if win.resetsAt > now {
                            Text("Resets in \(formatDuration(win.resetsAt - now))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(pal.faint.swiftUI)
                        }
                        Spacer()
                        if let runsOut = win.runsOutInSeconds(now: now) {
                            Text("Runs out in ~\(formatDuration(runsOut))")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(pal.warn.swiftUI)
                        }
                    }
                }
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(pal.card.swiftUI))
    }

    private var antigravityQuickSyncBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 11))
                .foregroundStyle(pal.accent.swiftUI)
            TextField("Antigravity 5h % used (e.g. 30)", text: $agUsed5hInput)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(pal.text.swiftUI)
                .onSubmit(syncAntigravity)
            Button("Sync", action: syncAntigravity)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pal.accent.swiftUI)
                .disabled(Double(agUsed5hInput.trimmingCharacters(in: .whitespaces)) == nil)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.well.swiftUI))
    }

    private var customSourceAdder: some View {
        HStack(spacing: 8) {
            TextField("Add JSON path or https:// URL…", text: $newSourceInput)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(pal.text.swiftUI)
                .onSubmit(addSource)
            Button("Add", action: addSource)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pal.accent.swiftUI)
                .disabled(newSourceInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(pal.well.swiftUI))
    }

    private func syncAntigravity() {
        guard let pct = Double(agUsed5hInput.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        AIUsageService.writeAntigravityQuota(fiveHourUsed: pct, sevenDayUsed: nil)
        agUsed5hInput = ""
        state.aiUsage.refresh()
    }

    private func addSource() {
        let trimmed = newSourceInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.updateConfig { cfg in
            if !cfg.ai.sources.contains(trimmed) {
                cfg.ai.sources.append(trimmed)
            }
        }
        newSourceInput = ""
    }

    private func windowLabel(_ w: AIWindow) -> String {
        if !w.label.isEmpty { return w.label }
        if w.lengthSeconds > 0 && w.lengthSeconds <= 8 * 3600 { return "Session (5h)" }
        if w.lengthSeconds >= 5 * 86_400 && w.lengthSeconds <= 9 * 86_400 { return "Weekly" }
        if w.lengthSeconds > 20 * 86_400 { return "Monthly" }
        return "Limit"
    }

    private func formatDuration(_ seconds: Int64) -> String {
        let mins = seconds / 60
        let hrs = mins / 60
        let days = hrs / 24
        if days > 0 { return "\(days)d \(hrs % 24)h" }
        if hrs > 0 { return "\(hrs)h \(mins % 60)m" }
        return "\(max(mins, 1))m"
    }
}
