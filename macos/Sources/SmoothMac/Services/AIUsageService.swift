import Foundation
import SmoothCore

@MainActor
final class AIUsageService: ObservableObject {
    @Published var plans: [AIPlan] = []
    @Published var lastUpdated: Date? = nil

    private var timer: Timer?
    private var config: AIConfig

    init(config: AIConfig) {
        self.config = config
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func updateConfig(_ config: AIConfig) {
        self.config = config
        refresh()
    }

    func refresh() {
        let cfg = config
        Task.detached(priority: .utility) {
            let result = await Self.scanAll(config: cfg)
            await MainActor.run { [weak self] in
                self?.plans = result
                self?.lastUpdated = Date()
            }
        }
    }

    nonisolated private static func scanAll(config: AIConfig) async -> [AIPlan] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let now = Int64(Date().timeIntervalSince1970)
        var all: [AIPlan] = []

        // 1. Claude Code statusline file + Claude Desktop history on macOS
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

        // 2. Codex CLI sessions (~/.codex/sessions)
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

        // 3. T3 Code provider caches (~/.t3/caches/*.json)
        if config.t3 {
            let t3Dir = home.appendingPathComponent(".t3/caches", isDirectory: true)
            if let urls = try? fm.contentsOfDirectory(at: t3Dir, includingPropertiesForKeys: nil) {
                var t3Plans: [AIPlan] = []
                for url in urls where url.pathExtension == "json" {
                    if let text = try? String(contentsOf: url, encoding: .utf8),
                       let plan = AIUsageParser.parseT3Cache(text) {
                        t3Plans.append(plan)
                    }
                }
                let newest = t3Plans.map(\.seen).max() ?? 0
                t3Plans.removeAll { $0.seen <= newest - 86_400 && newest > 86_400 }
                all.append(contentsOf: t3Plans)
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
                case "claude": return 0
                case "codex": return 1
                default: return 2
                }
            }
            let ra = rank(a.id), rb = rank(b.id)
            if ra != rb { return ra < rb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return merged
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
