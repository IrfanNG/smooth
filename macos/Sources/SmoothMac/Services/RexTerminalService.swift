import AppKit
import SmoothCore

/// Integrates with **Rex Terminal** (Superlogical, built on libghostty + OSC 7501):
/// - Polls `rex ls --json` when Rex is running (zero overhead when Rex is closed)
/// - Also reads instant Lua hook updates from `~/Library/Application Support/Smooth/rex-agents.json`
/// - Surfaces working / needs-input / completed agents on Smooth's Dynamic Pill and focuses the exact Rex block on click.
@MainActor
final class RexTerminalService: ObservableObject {
    @Published var blocks: [RexAgentBlock] = []
    @Published var activeAlert: RexAlertEvent? = nil
    @Published var isRexAvailable: Bool = false

    private var mode: RexAgentsMode
    private var timer: Timer?
    private var alertDismissTask: Task<Void, Never>?
    private var isRefreshing: Bool = false

    nonisolated static var hookFileURL: URL {
        SmoothConfig.appSupportDirectory.appendingPathComponent("rex-agents.json")
    }

    static let luaHookSnippet = """
    -- Add to ~/.config/rex/init.lua to push instant agent alerts to Smooth:
    rex.on("terminal.program_status_changed", function(ev)
      local out = os.getenv("HOME") .. "/Library/Application Support/Smooth/rex-agents.json"
      local f = io.open(out, "w")
      if f then
        f:write(rex.json.encode({
          {
            id = ev.block_id or "rex-main",
            title = ev.title or ev.program or "Rex Agent",
            program = ev.program or "",
            status = ev.status or "idle",
            detail = ev.message or ""
          }
        }))
        f:close()
      end
    end)
    """

    init(mode: RexAgentsMode) {
        self.mode = mode
        refresh()
        let t = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        t.tolerance = 3.0
        timer = t
    }

    deinit {
        timer?.invalidate()
    }

    func updateMode(_ mode: RexAgentsMode) {
        self.mode = mode
        if mode == .off {
            blocks = []
            activeAlert = nil
        } else {
            refresh()
        }
    }

    var workingBlocks: [RexAgentBlock] {
        blocks.filter { $0.phase == .working }
    }

    var attentionBlocks: [RexAgentBlock] {
        blocks.filter { $0.phase == .needsInput || $0.phase == .failed }
    }

    var activeOrAttentionBlocks: [RexAgentBlock] {
        blocks.filter { $0.phase != .idle }
    }

    func dismissAlert() {
        alertDismissTask?.cancel()
        activeAlert = nil
    }

    func refresh() {
        guard mode != .off, !isRefreshing else { return }
        isRefreshing = true
        let currentMode = mode
        let rexRunning = isRexProcessRunning()

        Task.detached(priority: .utility) {
            let cliPath = Self.findRexBinary()
            var merged: [RexAgentBlock] = []

            // 1. Read official Rex CLI (`Rex Server.app/Contents/MacOS/rex`) when Rex is running
            if rexRunning, let bin = cliPath {
                // Local host ("This Mac")
                let localSessions = Self.runRex(bin, args: ["--autostart=false", "--timeout", "2s", "ls", "--json"])
                let localWindows = Self.runRex(bin, args: ["--autostart=false", "--timeout", "2s", "window", "ls", "--json"])
                let localBlocks = Self.runRex(bin, args: ["--autostart=false", "--timeout", "2s", "block", "ls", "--json"])
                merged.append(contentsOf: RexParser.parseRexResources(
                    sessionsJSON: localSessions,
                    windowsJSON: localWindows,
                    blocksJSON: localBlocks,
                    hostLabel: "This Mac"
                ))

                // Remote hosts (e.g. hermes@43.160.244.99, Tailscale hosts)
                if let hostsJSON = Self.runRex(bin, args: ["--autostart=false", "--timeout", "2s", "hosts", "--json"]) {
                    let remoteHosts = RexParser.parseHostsJSON(hostsJSON)
                    for host in remoteHosts.prefix(4) {
                        let rSessions = Self.runRex(bin, args: ["-S", host, "--autostart=false", "--timeout", "2s", "ls", "--json"])
                        guard rSessions != nil else { continue }
                        let rWindows = Self.runRex(bin, args: ["-S", host, "--autostart=false", "--timeout", "2s", "window", "ls", "--json"])
                        let rBlocks = Self.runRex(bin, args: ["-S", host, "--autostart=false", "--timeout", "2s", "block", "ls", "--json"])
                        merged.append(contentsOf: RexParser.parseRexResources(
                            sessionsJSON: rSessions,
                            windowsJSON: rWindows,
                            blocksJSON: rBlocks,
                            hostLabel: host
                        ))
                    }
                }
            }

            // 2. Also read instant Lua hook snapshot if fresh (< 10 minutes old)
            let hookURL = Self.hookFileURL
            if let text = try? String(contentsOf: hookURL, encoding: .utf8),
               let attrs = try? FileManager.default.attributesOfItem(atPath: hookURL.path),
               let mod = attrs[.modificationDate] as? Date,
               Date().timeIntervalSince(mod) < 600 {
                let hookBlocks = RexParser.parseLuaHookJSON(text)
                for hb in hookBlocks {
                    if let idx = merged.firstIndex(where: { $0.id == hb.id }) {
                        merged[idx] = hb
                    } else {
                        merged.append(hb)
                    }
                }
            }

            let snapshot = merged
            let available = cliPath != nil || rexRunning || FileManager.default.fileExists(atPath: "/Applications/Rex.app")
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isRefreshing = false
                if self.isRexAvailable != available {
                    self.isRexAvailable = available
                }
                if self.blocks != snapshot {
                    let alerts = RexParser.diffAlerts(previous: self.blocks, current: snapshot, mode: currentMode)
                    self.blocks = snapshot
                    if let latest = alerts.last {
                        self.showAlert(latest)
                    }
                }
            }
        }
    }

    func focusRex(blockID: String? = nil, hostLabel: String? = nil) {
        dismissAlert()
        // Bring existing Rex Terminal window to front (never launch a duplicate GUI app)
        let running = NSWorkspace.shared.runningApplications.first { app in
            let bid = (app.bundleIdentifier ?? "").lowercased()
            let name = (app.localizedName ?? "").lowercased()
            return bid.contains("rex") || name == "rex" || name == "rex terminal"
        }
        if let running {
            running.unhide()
            running.activate()
        } else if FileManager.default.fileExists(atPath: "/Applications/Rex.app") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Rex.app"))
        }

        // Focus specific Rex pane/block via `rex focus <blockID>` when Rex CLI is available
        if let blockID, !blockID.isEmpty, let bin = Self.findRexBinary() {
            let host = hostLabel
            Task.detached(priority: .userInitiated) {
                var args = ["--autostart=false", "--timeout", "2s"]
                if let host, !host.isEmpty, host != "This Mac" {
                    args += ["-S", host]
                }
                args += ["focus", blockID]
                _ = Self.runRex(bin, args: args)
            }
        }
    }

    private func showAlert(_ alert: RexAlertEvent) {
        activeAlert = alert
        if let sound = NSSound(named: NSSound.Name("Pop")) {
            sound.play()
        }
        alertDismissTask?.cancel()
        alertDismissTask = Task {
            // Keep needsInput visible longer than done
            let delay: UInt64 = alert.phase == .needsInput ? 20_000_000_000 : 8_000_000_000
            try? await Task.sleep(nanoseconds: delay)
            if !Task.isCancelled {
                activeAlert = nil
            }
        }
    }

    /// Safely appends the Smooth notification hook to `~/.config/rex/init.lua` if not already installed.
    @discardableResult
    func installLuaHookIfNeeded() -> Bool {
        let fm = FileManager.default
        let configDir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".config/rex", isDirectory: true)
        let initFile = configDir.appendingPathComponent("init.lua")
        try? fm.createDirectory(at: configDir, withIntermediateDirectories: true)

        let existing = (try? String(contentsOf: initFile, encoding: .utf8)) ?? ""
        if existing.contains("rex-agents.json") {
            return true
        }
        let updated = existing.isEmpty ? Self.luaHookSnippet + "\n" : existing + "\n\n" + Self.luaHookSnippet + "\n"
        do {
            try updated.write(to: initFile, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    private func isRexProcessRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            let bid = (app.bundleIdentifier ?? "").lowercased()
            let name = (app.localizedName ?? "").lowercased()
            return bid.contains("rex") || name == "rex" || name == "rex terminal"
        }
    }

    nonisolated private static func findRexBinary() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let dir = ProcessInfo.processInfo.environment["REX_BIN_DIR"], !dir.isEmpty {
            candidates.append((dir as NSString).appendingPathComponent("rex"))
        }
        candidates.append(contentsOf: [
            // Official macOS Rex Server & CLI binary location!
            "\(home)/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
            "/opt/homebrew/bin/rex",
            "/usr/local/bin/rex",
            "\(home)/.local/bin/rex"
        ])
        for path in candidates {
            guard fm.isExecutableFile(atPath: path) else { continue }
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            // Safety guard: NEVER execute the GUI client (/Applications/Rex.app/Contents/MacOS/Rex)!
            if resolved.contains("/Rex.app/Contents/MacOS/") { continue }
            return path
        }
        return nil
    }

    nonisolated private static func runRex(_ binary: String, args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
