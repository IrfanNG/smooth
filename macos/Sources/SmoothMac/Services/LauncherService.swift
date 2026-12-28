import AppKit
import SmoothCore

struct InstalledApp: Identifiable, Equatable, Sendable {
    let id: String // bundleID or path
    let name: String
    let path: String
    let bundleID: String?
}

struct FileHit: Identifiable, Equatable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
}

struct SystemPaneEntry: Identifiable, Equatable, Sendable {
    var id: String { url }
    let title: String
    let subtitle: String
    let symbol: String
    let url: String
}

enum SearchHitKind: Equatable {
    case calculation(expression: String, answer: String)
    case command(SmoothCommand)
    case app(InstalledApp)
    case setting(SystemPaneEntry)
    case file(FileHit)
    case url(String)
    case webShortcut(site: String, url: String)
    case webSearch(engine: String, url: String)
}

struct LauncherHit: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let category: String
    let kind: SearchHitKind
    let score: Int
}

@MainActor
final class LauncherService: ObservableObject {
    @Published var installedApps: [InstalledApp] = []
    @Published var recentFiles: [FileHit] = []
    @Published var fileHits: [FileHit] = []

    private var iconCache: [String: NSImage] = [:]
    private var fileSearchTask: Task<Void, Never>?

    static let systemPanes: [SystemPaneEntry] = [
        .init(title: "Wi-Fi Settings", subtitle: "Networks and internet", symbol: "wifi", url: "x-apple.systempreferences:com.apple.wifi-settings-extension"),
        .init(title: "Bluetooth", subtitle: "Headphones and devices", symbol: "dot.radiowaves.left.and.right", url: "x-apple.systempreferences:com.apple.BluetoothSettings"),
        .init(title: "Sound", subtitle: "Output, input and volume", symbol: "speaker.wave.2.fill", url: "x-apple.systempreferences:com.apple.Sound-Settings.extension"),
        .init(title: "Displays", subtitle: "Resolution, Night Shift and arrangement", symbol: "display", url: "x-apple.systempreferences:com.apple.Displays-Settings.extension"),
        .init(title: "Battery", subtitle: "Power mode and energy", symbol: "battery.100", url: "x-apple.systempreferences:com.apple.Battery-Settings.extension"),
        .init(title: "Appearance", subtitle: "Light, Dark and accent colour", symbol: "paintbrush.fill", url: "x-apple.systempreferences:com.apple.Appearance-Settings.extension"),
        .init(title: "Desktop & Dock", subtitle: "Dock auto-hide and Stage Manager", symbol: "dock.rectangle", url: "x-apple.systempreferences:com.apple.Desktop-Settings.extension"),
        .init(title: "Storage", subtitle: "Free up Macintosh HD space", symbol: "internaldrive.fill", url: "x-apple.systempreferences:com.apple.settings.Storage"),
        .init(title: "Privacy & Security", subtitle: "Screen Recording and Accessibility", symbol: "hand.raised.fill", url: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"),
        .init(title: "Keyboard", subtitle: "Shortcuts and input sources", symbol: "keyboard", url: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
    ]

    init() {
        refreshIndex()
    }

    func refreshIndex() {
        Task.detached(priority: .utility) {
            let apps = Self.scanInstalledApps()
            let recents = Self.scanRecentFiles()
            await MainActor.run { [weak self] in
                self?.installedApps = apps
                self?.recentFiles = recents
            }
        }
    }

    func queryFiles(for query: String) {
        fileSearchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            fileHits = []
            return
        }
        fileSearchTask = Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            let hits = Self.runMdfind(query: trimmed, limit: 8)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                self?.fileHits = hits
            }
        }
    }

    func buildResults(query: String, engine: SearchEngineChoice) -> [LauncherHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var hits: [LauncherHit] = []

        // 1. Instant Calculator
        if let val = SmoothCalculator.evaluate(trimmed) {
            let answer = SmoothCalculator.format(val)
            hits.append(LauncherHit(
                id: "calc:\(trimmed)",
                title: answer,
                subtitle: "= \(trimmed)",
                category: "Calculator",
                kind: .calculation(expression: trimmed, answer: answer),
                score: 2200
            ))
        }

        // 2. Built-in Smooth Commands (`timer 10`, `focus 25`, `dark`, `screenshot`, ...)
        if let cmd = SmoothSearch.parseCommand(trimmed) {
            hits.append(LauncherHit(
                id: "cmd:\(cmd.title)",
                title: cmd.title,
                subtitle: "Smooth command",
                category: "Command",
                kind: .command(cmd),
                score: 2100
            ))
        }

        // 3. Web shortcut bangs (`yt lofi`, `gh smooth`, `maps klcc`)
        if let bang = SmoothSearch.webShortcut(for: trimmed) {
            hits.append(LauncherHit(
                id: "bang:\(bang.url)",
                title: "Search \(bang.name)",
                subtitle: bang.url,
                category: "Web",
                kind: .webShortcut(site: bang.name, url: bang.url),
                score: 2050
            ))
        }

        // 4. Direct URL (`github.com/IrfanNG/smooth`)
        if let url = SmoothSearch.detectURL(in: trimmed) {
            hits.append(LauncherHit(
                id: "url:\(url)",
                title: trimmed,
                subtitle: url,
                category: "Website",
                kind: .url(url),
                score: 1950
            ))
        }

        // 5. Installed macOS Apps
        for app in installedApps {
            if let s = SmoothSearch.score(query: trimmed, name: app.name) {
                hits.append(LauncherHit(
                    id: "app:\(app.id)",
                    title: app.name,
                    subtitle: app.path,
                    category: "App",
                    kind: .app(app),
                    score: s + 400
                ))
            }
        }

        // 6. macOS System Settings panes
        for pane in Self.systemPanes {
            if let s = SmoothSearch.score(query: trimmed, name: pane.title) {
                hits.append(LauncherHit(
                    id: "set:\(pane.id)",
                    title: pane.title,
                    subtitle: pane.subtitle,
                    category: "Settings",
                    kind: .setting(pane),
                    score: s + 120
                ))
            }
        }

        // 7. Spotlight File matches
        for file in fileHits {
            let s = SmoothSearch.score(query: trimmed, name: file.name) ?? 200
            hits.append(LauncherHit(
                id: "file:\(file.path)",
                title: file.name,
                subtitle: shortenedPath(file.path),
                category: file.isDirectory ? "Folder" : "File",
                kind: .file(file),
                score: s
            ))
        }

        hits.sort { $0.score > $1.score }
        var limited = Array(hits.prefix(10))

        // Always offer web search fallback at bottom
        if SmoothSearch.webShortcut(for: trimmed) == nil {
            let url = engine.searchURL(for: trimmed)
            limited.append(LauncherHit(
                id: "web:\(trimmed)",
                title: "Search \(engine.displayName) for “\(trimmed)”",
                subtitle: url,
                category: "Web",
                kind: .webSearch(engine: engine.displayName, url: url),
                score: 1
            ))
        }

        return limited
    }

    func icon(forPath path: String) -> NSImage {
        if let cached = iconCache[path] { return cached }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: 64, height: 64)
        iconCache[path] = img
        return img
    }

    func openApp(_ app: InstalledApp) {
        let url = URL(fileURLWithPath: app.path)
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg)
    }

    func openFile(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func shortenedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    // MARK: - Background Scanners

    nonisolated private static func scanInstalledApps() -> [InstalledApp] {
        let fm = FileManager.default
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]

        var seenNames = Set<String>()
        var result: [InstalledApp] = []

        for root in roots {
            guard let items = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items where url.pathExtension == "app" {
                let name = url.deletingPathExtension().lastPathComponent
                let key = name.lowercased()
                guard !seenNames.contains(key) else { continue }
                seenNames.insert(key)
                let bundle = Bundle(url: url)
                let bid = bundle?.bundleIdentifier
                result.append(InstalledApp(
                    id: bid ?? url.path,
                    name: name,
                    path: url.path,
                    bundleID: bid
                ))
            }
        }

        // Add Finder explicitly (lives in CoreServices)
        let finderPath = "/System/Library/CoreServices/Finder.app"
        if fm.fileExists(atPath: finderPath), !seenNames.contains("finder") {
            result.append(InstalledApp(id: "com.apple.finder", name: "Finder", path: finderPath, bundleID: "com.apple.finder"))
        }

        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }

    nonisolated private static func scanRecentFiles() -> [FileHit] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let dirs = [
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true)
        ]

        var entries: [(Date, FileHit)] = []
        for dir in dirs {
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in urls {
                let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey])
                let mod = vals?.contentModificationDate ?? .distantPast
                let isDir = vals?.isDirectory ?? false
                entries.append((mod, FileHit(name: url.lastPathComponent, path: url.path, isDirectory: isDir)))
            }
        }

        entries.sort { $0.0 > $1.0 }
        return entries.prefix(8).map(\.1)
    }

    nonisolated private static func runMdfind(query: String, limit: Int) -> [FileHit] {
        let safe = query.replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "'", with: "")
        guard !safe.isEmpty else { return [] }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        proc.arguments = ["-onlyin", home, "-name", safe]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        do {
            try proc.run()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard let out = String(data: data, encoding: .utf8) else { return [] }
        let fm = FileManager.default
        var hits: [FileHit] = []
        for line in out.split(whereSeparator: \.isNewline) {
            let p = String(line)
            if p.contains("/Library/") || p.hasSuffix(".app") { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: p, isDirectory: &isDir) else { continue }
            hits.append(FileHit(name: URL(fileURLWithPath: p).lastPathComponent, path: p, isDirectory: isDir.boolValue))
            if hits.count >= limit { break }
        }
        return hits
    }
}
