import AppKit
import SmoothCore

struct DockAppItem: Identifiable, Equatable {
    let id: String // bundleIdentifier
    let name: String
    let bundleURL: URL?
    let isRunning: Bool
    let isActive: Bool
    let isPinned: Bool
    let pid: pid_t?

    static func == (lhs: DockAppItem, rhs: DockAppItem) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.isRunning == rhs.isRunning
            && lhs.isActive == rhs.isActive
            && lhs.isPinned == rhs.isPinned
    }
}

@MainActor
final class AppsService: ObservableObject {
    @Published var apps: [DockAppItem] = []

    private var iconCache: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []
    private var pinnedBundleIDs: [String] = []

    nonisolated private static var dockBackupURL: URL {
        SmoothConfig.appSupportDirectory.appendingPathComponent("dock-state.json")
    }

    init(pinnedBundleIDs: [String]) {
        self.pinnedBundleIDs = pinnedBundleIDs
        refresh()

        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
            observers.append(token)
        }
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in observers {
            nc.removeObserver(obs)
        }
    }

    func updatePinned(_ bundleIDs: [String]) {
        pinnedBundleIDs = bundleIDs
        refresh()
    }

    func refresh() {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        let runningByID = Dictionary(
            running.compactMap { app -> (String, NSRunningApplication)? in
                guard let bid = app.bundleIdentifier else { return nil }
                return (bid, app)
            },
            uniquingKeysWith: { first, _ in first }
        )

        var seen = Set<String>()
        var result: [DockAppItem] = []

        // Pinned apps first
        for bid in pinnedBundleIDs {
            seen.insert(bid)
            if let run = runningByID[bid] {
                result.append(DockAppItem(
                    id: bid,
                    name: run.localizedName ?? bid,
                    bundleURL: run.bundleURL,
                    isRunning: true,
                    isActive: run.isActive,
                    isPinned: true,
                    pid: run.processIdentifier
                ))
            } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let name = FileManager.default.displayName(atPath: url.path)
                    .replacingOccurrences(of: ".app", with: "")
                result.append(DockAppItem(
                    id: bid,
                    name: name,
                    bundleURL: url,
                    isRunning: false,
                    isActive: false,
                    isPinned: true,
                    pid: nil
                ))
            }
        }

        // Remaining running apps
        for app in running {
            guard let bid = app.bundleIdentifier, !seen.contains(bid) else { continue }
            seen.insert(bid)
            result.append(DockAppItem(
                id: bid,
                name: app.localizedName ?? bid,
                bundleURL: app.bundleURL,
                isRunning: true,
                isActive: app.isActive,
                isPinned: false,
                pid: app.processIdentifier
            ))
        }

        apps = result
    }

    func icon(for item: DockAppItem) -> NSImage {
        if let cached = iconCache[item.id] {
            return cached
        }
        let img: NSImage
        if let url = item.bundleURL {
            img = NSWorkspace.shared.icon(forFile: url.path)
        } else if let run = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == item.id }),
                  let appIcon = run.icon {
            img = appIcon
        } else {
            img = NSImage(systemSymbolName: "app.fill", accessibilityDescription: item.name) ?? NSImage()
        }
        img.size = NSSize(width: 64, height: 64)
        iconCache[item.id] = img
        return img
    }

    func activateOrLaunch(_ item: DockAppItem) {
        if let run = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == item.id }) {
            if run.isActive {
                run.hide()
            } else {
                run.unhide()
                run.activate()
            }
            return
        }

        if let url = item.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.id) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        }
    }

    func quit(_ item: DockAppItem) {
        NSWorkspace.shared.runningApplications
            .first(where: { $0.bundleIdentifier == item.id })?
            .terminate()
    }

    func revealInFinder(_ item: DockAppItem) {
        if let url = item.bundleURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - Safe macOS Dock Replacement / Auto-Hide (Always Restorable!)

    struct DockBackup: Codable {
        let wasAutoHidden: Bool
        let previousDelay: String?
        let previousOrientation: String?
    }

    nonisolated static func setDockAutoHideEnabled(_ hide: Bool, barEdge: BarEdge = .bottom) {
        if hide {
            if !FileManager.default.fileExists(atPath: dockBackupURL.path) {
                let currentAutoHide = readDefaultsValue(key: "autohide")
                let wasHidden = (currentAutoHide == "1" || currentAutoHide?.lowercased() == "true")
                let prevDelay = readDefaultsValue(key: "autohide-delay")
                let prevOrientation = readDefaultsValue(key: "orientation")
                let dir = SmoothConfig.appSupportDirectory
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let backup = DockBackup(
                    wasAutoHidden: wasHidden,
                    previousDelay: prevDelay,
                    previousOrientation: prevOrientation
                )
                if let data = try? JSONEncoder().encode(backup) {
                    try? data.write(to: dockBackupURL, options: .atomic)
                }
            }
            // Move hidden Dock off the bottom edge so it never peeks behind Smooth in Mission Control
            let hiddenSide = (barEdge == .bottom) ? "left" : "bottom"
            applyDockState(autoHide: true, delay: "1000", orientation: hiddenSide)
        } else {
            restoreDockIfNeeded()
        }
    }

    nonisolated static func restoreDockIfNeeded() {
        guard let data = try? Data(contentsOf: dockBackupURL),
              let backup = try? JSONDecoder().decode(DockBackup.self, from: data)
        else { return }
        applyDockState(
            autoHide: backup.wasAutoHidden,
            delay: backup.previousDelay,
            orientation: backup.previousOrientation
        )
        try? FileManager.default.removeItem(at: dockBackupURL)
    }

    nonisolated private static func readDefaultsValue(key: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["read", "com.apple.dock", key]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (out?.isEmpty == false) ? out : nil
    }

    nonisolated private static func applyDockState(autoHide: Bool, delay: String?, orientation: String?) {
        runDefaults(["write", "com.apple.dock", "autohide", "-bool", autoHide ? "true" : "false"])
        if let delay {
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", delay])
        } else {
            runDefaults(["delete", "com.apple.dock", "autohide-delay"])
        }
        if let orientation {
            runDefaults(["write", "com.apple.dock", "orientation", "-string", orientation])
        } else {
            runDefaults(["delete", "com.apple.dock", "orientation"])
        }

        let kill = Process()
        kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        kill.arguments = ["Dock"]
        try? kill.run()
    }

    nonisolated private static func runDefaults(_ args: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}
