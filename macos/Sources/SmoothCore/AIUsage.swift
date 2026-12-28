import Foundation

/// Exact Swift port of Smooth's `crates/core/src/usage.rs`:
/// reads local AI usage limits from Claude Code, Claude Desktop, Codex CLI, T3 Code,
/// and custom JSON/HTTPS sources without signing into anything.
public struct AIWindow: Equatable, Codable, Sendable, Identifiable {
    public var id: String { "\(label)-\(lengthSeconds)-\(resetsAt)" }
    public var label: String
    /// Percentage used (0...100).
    public var used: Double
    /// Unix timestamp in seconds; 0 if unknown.
    public var resetsAt: Int64
    /// Window length in seconds (e.g. 5h = 18000, 7d = 604800).
    public var lengthSeconds: Int64

    public init(label: String = "", used: Double, resetsAt: Int64 = 0, lengthSeconds: Int64 = 0) {
        self.label = label
        self.used = used
        self.resetsAt = resetsAt
        self.lengthSeconds = lengthSeconds
    }

    public func current(now: Int64) -> AIWindow {
        let over = resetsAt > 0 && now >= resetsAt
        return AIWindow(label: label, used: over ? 0.0 : used, resetsAt: resetsAt, lengthSeconds: lengthSeconds)
    }

    /// Fraction of window elapsed (0...1), if reset time & length are known.
    public func elapsedFraction(now: Int64) -> Double? {
        let left = resetsAt - now
        guard lengthSeconds > 0, left > 0, left <= lengthSeconds else { return nil }
        return 1.0 - Double(left) / Double(lengthSeconds)
    }

    /// Predicted seconds until 100% used at current pace, if before reset.
    public func runsOutInSeconds(now: Int64) -> Int64? {
        let left = resetsAt - now
        let gone = lengthSeconds - left
        if left <= 0 || gone <= lengthSeconds / 20 || used <= 1.0 {
            return nil
        }
        let empty = Int64((100.0 - used) * Double(gone) / used)
        return empty < left ? max(empty, 0) : nil
    }
}

public struct AIPlan: Equatable, Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var maker: String
    public var windows: [AIWindow]
    public var seen: Int64
    public var spare: UInt32

    public init(id: String, name: String, maker: String, windows: [AIWindow], seen: Int64 = 0, spare: UInt32 = 0) {
        self.id = id
        self.name = name
        self.maker = maker
        self.windows = windows
        self.seen = seen
        self.spare = spare
    }

    public func mainWindow(choice: AINumberChoice, now: Int64) -> AIWindow? {
        let whole = windows.filter { $0.label.isEmpty }
        let pool = (whole.isEmpty ? windows : whole).map { $0.current(now: now) }
        switch choice {
        case .fullest:
            return pool.max(by: { $0.used < $1.used })
        case .session:
            return pool.min(by: { $0.lengthSeconds < $1.lengthSeconds })
        case .week:
            let week: Int64 = 7 * 86_400
            return pool.min(by: { abs($0.lengthSeconds - week) < abs($1.lengthSeconds - week) })
        }
    }
}

public enum AIUsageParser {
    private static let daySeconds: Int64 = 86_400

    public static func seats(config: AIConfig, plans: [AIPlan]) -> [AISeat] {
        var makers: [String] = []
        return plans.map { plan in
            let isFirst = !makers.contains(plan.maker)
            if isFirst { makers.append(plan.maker) }
            if let explicit = config.accounts[plan.id] {
                return explicit
            }
            return (isFirst && makers.count <= 3) ? .bar : .panel
        }
    }

    public static func merge(_ all: [AIPlan]) -> [AIPlan] {
        var out: [AIPlan] = []
        for plan in all {
            if let idx = out.firstIndex(where: { $0.id == plan.id }) {
                let old: AIPlan
                if plan.seen > out[idx].seen {
                    old = out[idx]
                    out[idx] = plan
                } else {
                    old = plan
                }
                for wIdx in out[idx].windows.indices where out[idx].windows[wIdx].resetsAt == 0 {
                    let target = out[idx].windows[wIdx]
                    if let match = old.windows.first(where: {
                        $0.label == target.label && $0.lengthSeconds == target.lengthSeconds && $0.resetsAt > out[idx].seen
                    }) {
                        out[idx].windows[wIdx].resetsAt = match.resetsAt
                    }
                }
            } else {
                out.append(plan)
            }
        }
        return out
    }

    /// Claude Code status line JSON (`claude.json`).
    public static func parseClaudeStatusLine(_ json: String, seen: Int64) -> AIPlan? {
        guard let obj = decodeObject(json),
              let limits = obj["rate_limits"] as? [String: Any]
        else { return nil }

        func parseWin(_ key: String, _ length: Int64) -> AIWindow? {
            guard let w = limits[key] as? [String: Any],
                  let used = number(w, keys: ["used_percentage"])
            else { return nil }
            let resets = clampSeconds(number(w, keys: ["resets_at"]) ?? 0)
            return AIWindow(label: "", used: min(max(used, 0), 100), resetsAt: resets, lengthSeconds: length)
        }

        let windows = [
            parseWin("five_hour", 5 * 3600),
            parseWin("seven_day", 7 * daySeconds)
        ].compactMap { $0 }

        guard !windows.isEmpty else { return nil }
        return AIPlan(id: "claude", name: "Claude", maker: "Claude", windows: windows, seen: seen)
    }

    /// Claude Desktop `plan-usage-history.json`.
    public static func parseClaudeApp(_ json: String, now: Int64) -> AIPlan? {
        guard let obj = decodeObject(json),
              let samples = obj["samples"] as? [[String: Any]]
        else { return nil }

        var bestSeen: Int64 = -1
        var bestUsage: [String: Any]?
        for s in samples {
            guard let tMs = number(s, keys: ["t"]),
                  let u = s["u"] as? [String: Any]
            else { continue }
            let sec = clampSeconds(tMs / 1000.0)
            if sec >= bestSeen {
                bestSeen = sec
                bestUsage = u
            }
        }
        guard bestSeen >= 0, let last = bestUsage else { return nil }

        func parseWin(_ key: String, _ length: Int64) -> AIWindow? {
            guard let raw = number(last, keys: [key]) else { return nil }
            let clamped = min(max(raw, 0), 100)
            let effective = (now - bestSeen) >= length ? 0.0 : clamped
            return AIWindow(label: "", used: effective, resetsAt: 0, lengthSeconds: length)
        }

        let windows = [
            parseWin("fh", 5 * 3600),
            parseWin("sd", 7 * daySeconds)
        ].compactMap { $0 }

        guard !windows.isEmpty else { return nil }
        return AIPlan(id: "claude", name: "Claude", maker: "Claude", windows: windows, seen: bestSeen)
    }

    /// Codex CLI session JSONL (`~/.codex/sessions/...`).
    public static func parseCodexSession(_ jsonl: String, fallbackSeen: Int64) -> AIPlan? {
        let lines = jsonl.split(whereSeparator: \.isNewline).reversed()
        for lineSub in lines {
            let line = String(lineSub)
            guard line.contains("rate_limits"), let obj = decodeObject(line) else { continue }
            if let type = obj["type"] as? String, type != "event_msg" { continue }
            let payload = obj["payload"] as? [String: Any]
            if let pType = payload?["type"] as? String, pType != "token_count" { continue }

            guard let limits = (payload?["rate_limits"] as? [String: Any]) ?? (obj["rate_limits"] as? [String: Any]) else {
                continue
            }
            if let limitID = limits["limit_id"] as? String, !limitID.isEmpty, limitID != "codex" {
                continue
            }

            let seen = moment(obj["timestamp"]) ?? fallbackSeen
            var windows: [AIWindow] = []
            for key in ["primary", "secondary"] {
                guard let w = limits[key] as? [String: Any],
                      let used = number(w, keys: ["used_percent", "usedPercent"])
                else { continue }
                let len = number(w, keys: ["window_minutes"]).map { clampSeconds($0 * 60.0) }
                    ?? (key == "primary" ? 5 * 3600 : 7 * daySeconds)
                let resets: Int64
                if let r = number(w, keys: ["resets_at", "resetsAt", "reset_at"]) {
                    resets = clampSeconds(r)
                } else if let delta = number(w, keys: ["resets_in_seconds"]) {
                    resets = seen + clampSeconds(delta)
                } else {
                    resets = 0
                }
                windows.append(AIWindow(label: "", used: min(max(used, 0), 100), resetsAt: resets, lengthSeconds: len))
            }
            if !windows.isEmpty {
                return AIPlan(id: "codex", name: "Codex", maker: "Codex", windows: windows, seen: seen)
            }
        }
        return nil
    }

    /// T3 Code provider cache (`~/.t3/caches/*.json`).
    public static func parseT3Cache(_ json: String) -> AIPlan? {
        guard let obj = decodeObject(json) else { return nil }
        if let enabled = obj["enabled"] as? Bool, !enabled { return nil }
        guard let limits = obj["usageLimits"] as? [String: Any],
              let rawWindows = limits["windows"] as? [[String: Any]]
        else { return nil }

        let genericLabels: Set<String> = ["", "Session", "Weekly", "Monthly", "Overall"]
        let windows: [AIWindow] = rawWindows.compactMap { w in
            guard let used = number(w, keys: ["usedPercent"]) else { return nil }
            let rawLabel = (w["label"] as? String) ?? ""
            let label = genericLabels.contains(rawLabel) ? "" : rawLabel
            let resets = moment(w["resetsAt"]) ?? 0
            let len = clampSeconds((number(w, keys: ["windowDurationMins"]) ?? 0) * 60.0)
            return AIWindow(label: label, used: min(max(used, 0), 100), resetsAt: resets, lengthSeconds: len)
        }

        let driver = (obj["driver"] as? String) ?? ""
        let instance = (obj["instanceId"] as? String) ?? ""
        let maker: String
        switch driver {
        case "claudeAgent": maker = "Claude"
        case "opencode": maker = "OpenCode"
        default: maker = driver.prefix(1).uppercased() + driver.dropFirst()
        }
        let id: String
        switch instance {
        case "claudeAgent": id = "claude"
        case "": id = driver
        default: id = instance
        }
        guard !windows.isEmpty, !id.isEmpty else { return nil }
        let displayName = (obj["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? maker
        let seen = moment(limits["checkedAt"]) ?? 0
        let spare = UInt32(((limits["resetCredits"] as? [String: Any])?["availableCount"] as? Int) ?? 0)
        return AIPlan(id: id, name: displayName, maker: maker, windows: windows, seen: seen, spare: spare)
    }

    /// Custom user JSON: single object, array, or `{"accounts": [...]}`.
    public static func parseCustom(_ json: String, source: String, seen: Int64) -> [AIPlan] {
        if let t3 = parseT3Cache(json) {
            return [t3]
        }
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data)
        else { return [] }

        let list: [[String: Any]]
        if let arr = root as? [[String: Any]] {
            list = arr
        } else if let dict = root as? [String: Any] {
            if let accs = dict["accounts"] as? [[String: Any]] {
                list = accs
            } else {
                list = [dict]
            }
        } else {
            return []
        }

        return list.compactMap { item in
            guard let name = item["name"] as? String, !name.isEmpty,
                  let rawWins = item["windows"] as? [[String: Any]]
            else { return nil }

            let wins: [AIWindow] = rawWins.compactMap { w in
                guard let usedRaw = number(w, keys: ["used"]) else { return nil }
                let ofVal = number(w, keys: ["of"]).flatMap { $0 > 0 ? $0 : nil } ?? 100.0
                let pct = min(max((usedRaw / ofVal) * 100.0, 0), 100)
                let label = (w["label"] as? String) ?? ""
                let resets = moment(w["resets_at"]) ?? 0
                let len = clampSeconds((number(w, keys: ["minutes"]) ?? 0) * 60.0)
                return AIWindow(label: label, used: pct, resetsAt: resets, lengthSeconds: len)
            }
            guard !wins.isEmpty else { return nil }
            let itemSeen = moment(item["seen"]) ?? seen
            return AIPlan(id: "\(source)#\(name)", name: name, maker: name, windows: wins, seen: itemSeen)
        }
    }

    // MARK: - Helpers

    private static func decodeObject(_ json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj
    }

    private static func number(_ dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            guard let val = dict[key] else { continue }
            if let d = val as? Double { return d }
            if let i = val as? Int { return Double(i) }
            if let n = val as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue }
            if let s = val as? String, let d = Double(s) { return d }
        }
        return nil
    }

    private static func clampSeconds(_ v: Double) -> Int64 {
        Int64(min(max(v, 0), 1e11))
    }

    public static func moment(_ raw: Any?) -> Int64? {
        if let d = raw as? Double {
            return clampSeconds(d > 1e11 ? d / 1000.0 : d)
        }
        if let i = raw as? Int {
            let d = Double(i)
            return clampSeconds(d > 1e11 ? d / 1000.0 : d)
        }
        if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            return clampSeconds(d > 1e11 ? d / 1000.0 : d)
        }
        guard let s = raw as? String else { return nil }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let dt = isoFrac.date(from: s) {
            return Int64(dt.timeIntervalSince1970)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let dt = iso.date(from: s) {
            return Int64(dt.timeIntervalSince1970)
        }
        if s.count == 10 {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyy-MM-dd"
            if let dt = df.date(from: s) {
                return Int64(dt.timeIntervalSince1970)
            }
        }
        return nil
    }
}
