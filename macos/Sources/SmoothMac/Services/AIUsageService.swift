import Foundation
import SmoothCore

@MainActor
final class AIUsageService: ObservableObject {
    @Published var plans: [AIPlan] = []
    @Published var lastUpdated: Date? = nil
    @Published var quotaAlert: String? = nil

    private var timer: Timer?
    private var alertDismissTask: Task<Void, Never>?
    private var previousUsage: [String: Double] = [:]
    private var config: AIConfig

    init(config: AIConfig) {
        self.config = config
        refresh()
        let t = Timer.scheduledTimer(withTimeInterval: 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        t.tolerance = 20.0
        timer = t
    }

    deinit {
        timer?.invalidate()
    }

    func updateConfig(_ config: AIConfig) {
        self.config = config
        refresh()
    }

    func dismissAlert() {
        alertDismissTask?.cancel()
        quotaAlert = nil
    }

    func refresh() {
        let cfg = config
        Task.detached(priority: .utility) {
            let result = await Self.scanAll(config: cfg)
            await MainActor.run { [weak self] in
                self?.applyResult(result)
            }
        }
    }

    private func applyResult(_ nextPlans: [AIPlan]) {
        let now = Int64(Date().timeIntervalSince1970)
        for plan in nextPlans {
            guard let win = plan.mainWindow(choice: config.number, now: now) else { continue }
            if let old = previousUsage[plan.id],
               let turn = AIUsageParser.turn(was: old, is: win.used) {
                switch turn {
                case .nearlyOut:
                    showQuotaAlert("\(plan.name) limit nearly out (\(Int((100 - win.used).rounded()))% left)")
                case .fresh:
                    showQuotaAlert("\(plan.name) quota refreshed")
                }
            }
            previousUsage[plan.id] = win.used
        }
        if plans != nextPlans {
            plans = nextPlans
        }
        lastUpdated = Date()
    }

    private func showQuotaAlert(_ message: String) {
        quotaAlert = message
        alertDismissTask?.cancel()
        alertDismissTask = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled {
                quotaAlert = nil
            }
        }
    }

    /// Writes an exact Antigravity (Google AI Pro) quota snapshot to `~/Library/Application Support/Smooth/antigravity.json`.
    nonisolated static func writeAntigravityQuota(fiveHourUsed: Double, sevenDayUsed: Double?) {
        let now = Int64(Date().timeIntervalSince1970)
        var payload: [String: Any] = [
            "plan": "Google AI Pro",
            "seen": now,
            "five_hour": [
                "used_percentage": min(max(fiveHourUsed, 0), 100),
                "resets_at": now + 5 * 3600
            ]
        ]
        if let sd = sevenDayUsed {
            payload["seven_day"] = [
                "used_percentage": min(max(sd, 0), 100),
                "resets_at": now + 7 * 86_400
            ]
        }
        let dir = SmoothConfig.appSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("antigravity.json")
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: url, options: .atomic)
        }
    }

    nonisolated private static func scanAll(config: AIConfig) async -> [AIPlan] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let now = Int64(Date().timeIntervalSince1970)
        var all: [AIPlan] = []

        // 1. Antigravity (Google AI Pro)
        if config.antigravity {
            if let ag = scanAntigravity(home: home, now: now) {
                all.append(ag)
            }
        }

        // 2. Claude Code statusline file + Claude Desktop history on macOS
        if config.claude {
            let statusFile = SmoothConfig.appSupportDirectory.appendingPathComponent("claude.json")
            if let text = try? String(contentsOf: statusFile, encoding: .utf8),
               let seen = fileMTime(statusFile),
               let plan = AIUsageParser.parseClaudeStatusLine(text, seen: seen) {
                all.append(plan)
            }

            let claudeAppHistory = home
                .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
            if let text = try? String(contentsOf: claudeAppHistory, encoding: .utf8),
               let plan = AIUsageParser.parseClaudeApp(text, now: now) {
                all.append(plan)
            }
        }

        // 3. Codex CLI sessions (~/.codex/sessions)
        if config.codex {
            let codexHome: URL
            if let env = ProcessInfo.processInfo.environment["CODEX_HOME"], !env.isEmpty {
                codexHome = URL(fileURLWithPath: env, isDirectory: true)
            } else {
                codexHome = home.appendingPathComponent(".codex", isDirectory: true)
            }
            let sessionsDir = codexHome.appendingPathComponent("sessions", isDirectory: true)
            if let plan = scanCodexSessions(in: sessionsDir) {
                all.append(plan)
            }
        }

        // 4. Custom JSON files or HTTPS URLs
        for src in config.sources {
            let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let text = String(data: data, encoding: .utf8) {
                    all.append(contentsOf: AIUsageParser.parseCustom(text, source: trimmed, seen: now))
                }
            } else {
                let expanded = NSString(string: trimmed).expandingTildeInPath
                let url = URL(fileURLWithPath: expanded)
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    let seen = fileMTime(url) ?? now
                    all.append(contentsOf: AIUsageParser.parseCustom(text, source: trimmed, seen: seen))
                }
            }
        }

        var merged = AIUsageParser.merge(all)
        merged.sort { a, b in
            func rank(_ id: String) -> Int {
                switch id {
                case "antigravity": return 0
                case "claude": return 1
                case "codex": return 2
                default: return 3
                }
            }
            let ra = rank(a.id), rb = rank(b.id)
            if ra != rb { return ra < rb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return merged
    }

    nonisolated private static func scanAntigravity(home: URL, now: Int64) -> AIPlan? {
        let fm = FileManager.default
        let explicitCandidates = [
            SmoothConfig.appSupportDirectory.appendingPathComponent("antigravity.json"),
            home.appendingPathComponent(".gemini/antigravity/quota.json"),
            home.appendingPathComponent(".gemini/antigravity-cli/quota.json")
        ]

        // Prefer newest explicit quota file if present
        var bestExplicit: AIPlan? = nil
        for url in explicitCandidates {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let seen = fileMTime(url),
                  let parsed = AIUsageParser.parseAntigravity(text, seen: seen)
            else { continue }
            if bestExplicit == nil || parsed.seen > bestExplicit!.seen {
                bestExplicit = parsed
            }
        }
        if let bestExplicit {
            return bestExplicit
        }

        // Fallback: estimate Google AI Pro rolling 5h/7d activity if Antigravity is installed locally
        let agDirs = [
            home.appendingPathComponent(".gemini/antigravity", isDirectory: true),
            home.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
        ]
        guard agDirs.contains(where: { fm.fileExists(atPath: $0.path) }) else {
            return nil
        }

        var timestamps: [Int64] = []
        let cutoff = now - 7 * 86_400

        for dir in agDirs {
            // 1) history.jsonl lines with timestamps
            let history = dir.appendingPathComponent("history.jsonl")
            if let text = try? String(contentsOf: history, encoding: .utf8) {
                for line in text.split(whereSeparator: \.isNewline).suffix(600) {
                    if let data = String(line).data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let ts = AIUsageParser.moment(obj["timestamp"] ?? obj["createdAt"] ?? obj["time"]),
                       ts >= cutoff {
                        timestamps.append(ts)
                    }
                }
            }

            // 2) brain/<conv-id> folder modification times
            let brain = dir.appendingPathComponent("brain", isDirectory: true)
            if let entries = try? fm.contentsOfDirectory(
                at: brain,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) {
                for entry in entries {
                    if let dt = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                        let sec = Int64(dt.timeIntervalSince1970)
                        if sec >= cutoff {
                            timestamps.append(sec)
                        }
                    }
                }
            }
        }

        return AIUsageParser.estimateAntigravityFromActivity(timestamps: timestamps, now: now)
    }

    nonisolated private static func scanCodexSessions(in dir: URL) -> AIPlan? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var candidates: [(Date, URL)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                candidates.append((date, url))
            }
        }
        candidates.sort { $0.0 > $1.0 }

        for (date, url) in candidates.prefix(12) {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               let plan = AIUsageParser.parseCodexSession(text, fallbackSeen: Int64(date.timeIntervalSince1970)) {
                return plan
            }
        }
        return nil
    }

    nonisolated private static func fileMTime(_ url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date
        else { return nil }
        return Int64(date.timeIntervalSince1970)
    }
}
