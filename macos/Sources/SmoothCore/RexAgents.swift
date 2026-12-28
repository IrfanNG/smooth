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
    public var id: String // Rex block UUID ($REX_BLOCK)
    public var title: String
    public var sessionName: String
    public var program: String
    public var phase: RexAgentPhase
    public var detail: String
    public var updatedAt: Int64

    public init(
        id: String,
        title: String,
        sessionName: String = "",
        program: String = "",
        phase: RexAgentPhase,
        detail: String = "",
        updatedAt: Int64 = 0
    ) {
        self.id = id
        self.title = title
        self.sessionName = sessionName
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

    private static func parseBlockDict(_ dict: [String: Any], sessionName: String, now: Int64) -> RexAgentBlock? {
        let id = (dict["id"] as? String)
            ?? (dict["block_id"] as? String)
            ?? (dict["uuid"] as? String)
            ?? ""
        guard !id.isEmpty else { return nil }

        let statusObj = dict["program_status"] as? [String: Any]
        let rawPhase = (statusObj?["state"] as? String)
            ?? (statusObj?["status"] as? String)
            ?? (dict["program_status"] as? String)
            ?? (dict["status"] as? String)
            ?? (dict["phase"] as? String)
            ?? (dict["state"] as? String)
            ?? "idle"

        let phase = mapPhase(rawPhase)
        let title = (dict["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (statusObj?["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (dict["command"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (dict["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? "Rex Pane"
        let program = (dict["program"] as? String)
            ?? (dict["process"] as? String)
            ?? (statusObj?["program"] as? String)
            ?? ""
        let detail = (statusObj?["message"] as? String)
            ?? (statusObj?["detail"] as? String)
            ?? (dict["detail"] as? String)
            ?? (dict["message"] as? String)
            ?? ""
        let sess = (dict["session"] as? String) ?? sessionName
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
