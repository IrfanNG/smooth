import Foundation

/// Live agent status reported by Rex Terminal (Superlogical, built on libghostty + OSC 7501).
public enum RexAgentPhase: String, Codable, Equatable, Sendable {
    case working
    case needsInput
    case done
    case failed
    case idle

    public var label: String {
        switch self {
        case .working: return "Working"
        case .needsInput: return "Needs input"
        case .done: return "Done"
        case .failed: return "Failed"
        case .idle: return "Idle"
        }
    }

    public var isAlert: Bool {
        self == .needsInput || self == .done || self == .failed
    }
}

public struct RexAgentBlock: Identifiable, Codable, Equatable, Sendable {
    public var id: String // Rex block_id or window_id
    public var title: String
    public var sessionName: String
    public var hostLabel: String
    public var program: String
    public var phase: RexAgentPhase
    public var detail: String
    public var updatedAt: Int64

    public init(
        id: String,
        title: String,
        sessionName: String = "",
        hostLabel: String = "This Mac",
        program: String = "",
        phase: RexAgentPhase,
        detail: String = "",
        updatedAt: Int64 = 0
    ) {
        self.id = id
        self.title = title
        self.sessionName = sessionName
        self.hostLabel = hostLabel
        self.program = program
        self.phase = phase
        self.detail = detail
        self.updatedAt = updatedAt
    }
}

public struct RexAlertEvent: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let blockID: String
    public let title: String
    public let phase: RexAgentPhase
    public let detail: String

    public init(id: UUID = UUID(), blockID: String, title: String, phase: RexAgentPhase, detail: String = "") {
        self.id = id
        self.blockID = blockID
        self.title = title
        self.phase = phase
        self.detail = detail
    }
}

/// Parses both `rex ls --json` output and Lua `terminal.program_status_changed` hook snapshots
/// written to `~/Library/Application Support/Smooth/rex-agents.json`.
public enum RexParser {
    /// Parses `rex hosts --json` and returns remote host labels (e.g. `hermes@43.160.244.99`).
    public static func parseHostsJSON(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hosts = obj["hosts"] as? [[String: Any]]
        else { return [] }

        return hosts.compactMap { entry in
            let host = (entry["host"] as? [String: Any]) ?? entry
            let label = firstNonEmpty([host["label"], host["id"]])
            return label.isEmpty ? nil : label
        }
    }

    /// Combines real Rex CLI outputs (`rex ls --json`, `rex window ls --json`, `rex block ls --json`)
    /// for a given host into unified `RexAgentBlock` items.
    public static func parseRexResources(
        sessionsJSON: String?,
        windowsJSON: String?,
        blocksJSON: String?,
        hostLabel: String,
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> [RexAgentBlock] {
        var sessionLabels: [String: String] = [:]
        if let sJSON = sessionsJSON,
           let data = sJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let sessions = obj["sessions"] as? [[String: Any]] {
            for s in sessions {
                let sid = firstNonEmpty([s["session_id"], s["id"]])
                let lbl = firstNonEmpty([s["label"], s["name"]], fallback: sid)
                if !sid.isEmpty { sessionLabels[sid] = lbl }
            }
        }

        var windowInfo: [String: (title: String, session: String, phase: RexAgentPhase, detail: String)] = [:]
        var windowOnlyBlocks: [RexAgentBlock] = []
        if let wJSON = windowsJSON,
           let data = wJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let windows = obj["windows"] as? [[String: Any]] {
            for w in windows {
                let wid = firstNonEmpty([w["window_id"], w["id"]])
                guard !wid.isEmpty else { continue }
                let sid = firstNonEmpty([w["session_id"]])
                let sessName = sessionLabels[sid] ?? firstNonEmpty([w["session_label"], w["session"]], fallback: "")
                let title = firstNonEmpty([w["title"], w["label"], w["name"]], fallback: sessName.isEmpty ? "Rex Window" : sessName)
                let statusObj = w["program_status"] as? [String: Any]
                let rawPhase = firstNonEmpty([statusObj?["state"], statusObj?["status"], w["program_status"], w["status"], w["state"]], fallback: "idle")
                let detail = firstNonEmpty([statusObj?["message"], statusObj?["detail"], w["detail"], w["subtitle"]])
                let phase = mapPhase(rawPhase)
                windowInfo[wid] = (title, sessName, phase, detail)
                windowOnlyBlocks.append(RexAgentBlock(
                    id: wid,
                    title: title,
                    sessionName: sessName,
                    hostLabel: hostLabel,
                    program: firstNonEmpty([w["program"], statusObj?["program"]]),
                    phase: phase,
                    detail: detail.isEmpty ? hostLabel : detail,
                    updatedAt: now
                ))
            }
        }

        if let bJSON = blocksJSON,
           let data = bJSON.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let blocks = obj["blocks"] as? [[String: Any]],
           !blocks.isEmpty {
            return blocks.compactMap { b in
                let bid = firstNonEmpty([b["block_id"], b["id"], b["uuid"]])
                guard !bid.isEmpty else { return nil }
                let wid = firstNonEmpty([b["window_id"]])
                let win = windowInfo[wid]
                let sid = firstNonEmpty([b["session_id"]])
                let sessName = win?.session.isEmpty == false ? (win?.session ?? "") : (sessionLabels[sid] ?? sessionLabels.values.first ?? "")

                let statusObj = b["program_status"] as? [String: Any]
                let rawPhase = firstNonEmpty([
                    statusObj?["state"],
                    statusObj?["status"],
                    b["program_status"],
                    b["status"],
                    b["phase"],
                    b["state"]
                ], fallback: "")
                let phase = rawPhase.isEmpty ? (win?.phase ?? .idle) : mapPhase(rawPhase)

                let rawLabel = firstNonEmpty([b["title"], statusObj?["title"], b["label"], b["command"], b["name"]])
                let title: String
                if let winTitle = win?.title, !winTitle.isEmpty, (rawLabel.isEmpty || rawLabel == "shell") {
                    title = winTitle
                } else {
                    title = rawLabel.isEmpty ? (win?.title ?? "Rex Pane") : rawLabel
                }

                let program = firstNonEmpty([b["program"], b["process"], statusObj?["program"], b["flavor"]])
                let detail = firstNonEmpty([
                    statusObj?["message"],
                    statusObj?["detail"],
                    b["detail"],
                    b["message"],
                    win?.detail
                ], fallback: hostLabel)

                return RexAgentBlock(
                    id: bid,
                    title: title,
                    sessionName: sessName,
                    hostLabel: hostLabel,
                    program: program,
                    phase: phase,
                    detail: detail,
                    updatedAt: AIUsageParser.moment(b["updated_at"] ?? statusObj?["updated_at"]) ?? now
                )
            }
        }

        if !windowOnlyBlocks.isEmpty {
            return windowOnlyBlocks
        }

        // Last resort: return sessions list if neither windows nor blocks were returned
        return sessionLabels.map { sid, label in
            RexAgentBlock(id: sid, title: label, sessionName: label, hostLabel: hostLabel, phase: .idle, detail: hostLabel, updatedAt: now)
        }
    }

    public static func parseRexLsJSON(_ json: String, now: Int64 = Int64(Date().timeIntervalSince1970)) -> [RexAgentBlock] {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data)
        else { return [] }

        var out: [RexAgentBlock] = []
        collectBlocks(from: root, sessionName: "", now: now, into: &out)
        return out
    }

    public static func parseLuaHookJSON(_ json: String, now: Int64 = Int64(Date().timeIntervalSince1970)) -> [RexAgentBlock] {
        guard let data = json.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data)
        else { return [] }

        let list: [[String: Any]]
        if let arr = root as? [[String: Any]] {
            list = arr
        } else if let dict = root as? [String: Any], let blocks = dict["blocks"] as? [[String: Any]] {
            list = blocks
        } else if let dict = root as? [String: Any], let agents = dict["agents"] as? [[String: Any]] {
            list = agents
        } else if let dict = root as? [String: Any] {
            list = [dict]
        } else {
            return []
        }

        return list.compactMap { parseBlockDict($0, sessionName: "", now: now) }
    }

    /// Computes one-shot alert events when a Rex block transitions into `needsInput`, `done`, or `failed`.
    public static func diffAlerts(
        previous: [RexAgentBlock],
        current: [RexAgentBlock],
        mode: RexAgentsMode
    ) -> [RexAlertEvent] {
        guard mode != .off else { return [] }
        let prevMap = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0.phase) })
        var events: [RexAlertEvent] = []

        for block in current {
            let oldPhase = prevMap[block.id]
            guard oldPhase != block.phase else { continue }
            switch block.phase {
            case .needsInput, .failed:
                events.append(RexAlertEvent(
                    blockID: block.id,
                    title: block.title,
                    phase: block.phase,
                    detail: block.detail.isEmpty ? block.phase.label : block.detail
                ))
            case .done:
                if mode == .all && (oldPhase == .working || oldPhase == .needsInput) {
                    events.append(RexAlertEvent(
                        blockID: block.id,
                        title: block.title,
                        phase: .done,
                        detail: block.detail.isEmpty ? "Finished" : block.detail
                    ))
                }
            case .working, .idle:
                break
            }
        }
        return events
    }

    private static func collectBlocks(from node: Any, sessionName: String, now: Int64, into out: inout [RexAgentBlock]) {
        if let arr = node as? [Any] {
            for item in arr {
                collectBlocks(from: item, sessionName: sessionName, now: now, into: &out)
            }
            return
        }
        guard let dict = node as? [String: Any] else { return }

        let currentSession = (dict["session"] as? String)
            ?? (dict["session_name"] as? String)
            ?? ((dict["windows"] != nil || dict["tabs"] != nil) ? (dict["name"] as? String) : nil)
            ?? sessionName

        if let blocks = dict["blocks"] as? [[String: Any]] {
            for b in blocks {
                if let parsed = parseBlockDict(b, sessionName: currentSession, now: now) {
                    out.append(parsed)
                }
            }
        } else if let panes = dict["panes"] as? [[String: Any]] {
            for p in panes {
                if let parsed = parseBlockDict(p, sessionName: currentSession, now: now) {
                    out.append(parsed)
                }
            }
        } else if dict["windows"] == nil && dict["tabs"] == nil && dict["sessions"] == nil {
            if let parsed = parseBlockDict(dict, sessionName: currentSession, now: now) {
                out.append(parsed)
            }
        }

        for nestedKey in ["sessions", "windows", "tabs"] {
            if let nested = dict[nestedKey] {
                collectBlocks(from: nested, sessionName: currentSession, now: now, into: &out)
            }
        }
    }

    private static func firstNonEmpty(_ values: [Any?], fallback: String = "") -> String {
        for raw in values {
            if let s = raw as? String, !s.isEmpty {
                return s
            }
        }
        return fallback
    }

    private static func parseBlockDict(_ dict: [String: Any], sessionName: String, now: Int64) -> RexAgentBlock? {
        let id = firstNonEmpty([dict["id"], dict["block_id"], dict["uuid"]])
        guard !id.isEmpty else { return nil }

        let statusObj = dict["program_status"] as? [String: Any]
        let rawPhase = firstNonEmpty([
            statusObj?["state"],
            statusObj?["status"],
            dict["program_status"],
            dict["status"],
            dict["phase"],
            dict["state"]
        ], fallback: "idle")

        let phase = mapPhase(rawPhase)
        let title = firstNonEmpty([
            dict["title"],
            statusObj?["title"],
            dict["command"],
            dict["name"]
        ], fallback: "Rex Pane")
        let program = firstNonEmpty([
            dict["program"],
            dict["process"],
            statusObj?["program"]
        ])
        let detail = firstNonEmpty([
            statusObj?["message"],
            statusObj?["detail"],
            dict["detail"],
            dict["message"]
        ])
        let sess = firstNonEmpty([dict["session"]], fallback: sessionName)
        let updated = AIUsageParser.moment(dict["updated_at"] ?? statusObj?["updated_at"]) ?? now

        return RexAgentBlock(
            id: id,
            title: title,
            sessionName: sess,
            program: program,
            phase: phase,
            detail: detail,
            updatedAt: updated
        )
    }

    public static func mapPhase(_ raw: String) -> RexAgentPhase {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch s {
        case "working", "running", "busy", "active", "in_progress", "thinking":
            return .working
        case "waiting", "blocked", "needs_input", "needsinput", "input", "permission", "question", "attention", "approval":
            return .needsInput
        case "done", "completed", "complete", "finished", "success", "ready":
            return .done
        case "error", "failed", "failure", "crashed":
            return .failed
        default:
            return .idle
        }
    }
}
