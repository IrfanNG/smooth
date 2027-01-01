import Foundation

public enum BarEdge: String, Codable, CaseIterable, Sendable {
    case bottom
    case top
}

public enum HideMode: String, Codable, CaseIterable, Sendable {
    case never
    case covered
    case always
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable {
    case auto
    case dark
    case light
}

public enum GlassStyle: String, Codable, CaseIterable, Sendable {
    case live
    case wallpaper
    case solid
}

public enum IslandKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case cpu
    case memory
    case status
    case pill
    case apps
    case ai
    case disk

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: return "Processor"
        case .memory: return "Memory"
        case .status: return "Status & Clock"
        case .pill: return "Dynamic Pill"
        case .apps: return "Apps"
        case .ai: return "AI Limits"
        case .disk: return "Disk"
        }
    }

    public var isFixed: Bool {
        self == .pill || self == .apps
    }
}

public enum AINumberChoice: String, Codable, CaseIterable, Sendable {
    case fullest
    case session
    case week
}

public enum AICountMode: String, Codable, CaseIterable, Sendable {
    case left
    case used
}

public enum AIDetailMode: String, Codable, CaseIterable, Sendable {
    case rings
    case numbers
    case names
}

public enum AISeat: String, Codable, CaseIterable, Sendable {
    case bar
    case panel
    case hidden
}

public enum RexAgentsMode: String, Codable, CaseIterable, Sendable {
    case off
    case needed
    case all
}

public struct AIConfig: Codable, Equatable, Sendable {
    public var antigravity: Bool = true
    public var claude: Bool = true
    public var codex: Bool = true
    public var rexAgents: RexAgentsMode = .all
    public var number: AINumberChoice = .fullest
    public var count: AICountMode = .left
    public var detail: AIDetailMode = .rings
    public var sources: [String] = []
    public var accounts: [String: AISeat] = [:]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AIConfig()
        antigravity = try c.decodeIfPresent(Bool.self, forKey: .antigravity) ?? d.antigravity
        claude = try c.decodeIfPresent(Bool.self, forKey: .claude) ?? d.claude
        codex = try c.decodeIfPresent(Bool.self, forKey: .codex) ?? d.codex
        rexAgents = try c.decodeIfPresent(RexAgentsMode.self, forKey: .rexAgents) ?? d.rexAgents
        number = try c.decodeIfPresent(AINumberChoice.self, forKey: .number) ?? d.number
        count = try c.decodeIfPresent(AICountMode.self, forKey: .count) ?? d.count
        detail = try c.decodeIfPresent(AIDetailMode.self, forKey: .detail) ?? d.detail
        sources = try c.decodeIfPresent([String].self, forKey: .sources) ?? d.sources
        accounts = try c.decodeIfPresent([String: AISeat].self, forKey: .accounts) ?? d.accounts
    }

    public func shownRatio(usedFraction: Double) -> Double {
        let clamped = min(max(usedFraction, 0.0), 1.0)
        return count == .left ? (1.0 - clamped) : clamped
    }
}

public struct WeatherConfig: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var cityName: String = "Kuala Lumpur"
    public var latitude: Double = 3.1390
    public var longitude: Double = 101.6869
    public var useFahrenheit: Bool = false

    public init() {}
}

public struct SmoothConfig: Codable, Equatable, Sendable {
    public var userName: String = NSFullUserName().split(separator: " ").first.map(String.init) ?? "there"
    public var theme: ThemeMode = .auto
    public var glass: GlassStyle = .live
    public var glassStrength: Double = 0.72
    public var followWallpaperAccent: Bool = true
    public var customAccentHex: String = "#8b7cf6"
    public var motionStyle: MotionStyle = .springy
    public var motionSpeed: MotionSpeed = .normal

    public var barEdge: BarEdge = .bottom
    public var hideMode: HideMode = .never
    public var showBarOnAllScreens: Bool = true
    public var autoHideMacDock: Bool = true
    public var searchEngine: SearchEngineChoice = .google
    public var enabledIslands: [IslandKind] = [.cpu, .memory, .status, .pill, .apps, .ai, .disk]
    public var pinnedBundleIDs: [String] = [
        "com.apple.finder",
        "com.apple.Safari",
        "com.apple.Terminal",
        "com.apple.Notes",
        "com.apple.systempreferences"
    ]
    public var show24HourClock: Bool = true
    /// Off by default on macOS because the top Menu Bar already shows Wi-Fi, battery, date & time.
    public var showRedundantMenuBarStats: Bool = false
    public var clipboardHistoryEnabled: Bool = true
    public var detectScreenshots: Bool = true
    public var checkForUpdates: Bool = true

    public var ai: AIConfig = AIConfig()
    public var weather: WeatherConfig = WeatherConfig()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SmoothConfig()
        userName = try c.decodeIfPresent(String.self, forKey: .userName) ?? d.userName
        theme = try c.decodeIfPresent(ThemeMode.self, forKey: .theme) ?? d.theme
        glass = try c.decodeIfPresent(GlassStyle.self, forKey: .glass) ?? d.glass
        glassStrength = try c.decodeIfPresent(Double.self, forKey: .glassStrength) ?? d.glassStrength
        followWallpaperAccent = try c.decodeIfPresent(Bool.self, forKey: .followWallpaperAccent) ?? d.followWallpaperAccent
        customAccentHex = try c.decodeIfPresent(String.self, forKey: .customAccentHex) ?? d.customAccentHex
        motionStyle = try c.decodeIfPresent(MotionStyle.self, forKey: .motionStyle) ?? d.motionStyle
        motionSpeed = try c.decodeIfPresent(MotionSpeed.self, forKey: .motionSpeed) ?? d.motionSpeed
        barEdge = try c.decodeIfPresent(BarEdge.self, forKey: .barEdge) ?? d.barEdge
        hideMode = try c.decodeIfPresent(HideMode.self, forKey: .hideMode) ?? d.hideMode
        showBarOnAllScreens = try c.decodeIfPresent(Bool.self, forKey: .showBarOnAllScreens) ?? d.showBarOnAllScreens
        autoHideMacDock = try c.decodeIfPresent(Bool.self, forKey: .autoHideMacDock) ?? d.autoHideMacDock
        searchEngine = try c.decodeIfPresent(SearchEngineChoice.self, forKey: .searchEngine) ?? d.searchEngine
        enabledIslands = try c.decodeIfPresent([IslandKind].self, forKey: .enabledIslands) ?? d.enabledIslands
        pinnedBundleIDs = try c.decodeIfPresent([String].self, forKey: .pinnedBundleIDs) ?? d.pinnedBundleIDs
        show24HourClock = try c.decodeIfPresent(Bool.self, forKey: .show24HourClock) ?? d.show24HourClock
        showRedundantMenuBarStats = try c.decodeIfPresent(Bool.self, forKey: .showRedundantMenuBarStats) ?? d.showRedundantMenuBarStats
        clipboardHistoryEnabled = try c.decodeIfPresent(Bool.self, forKey: .clipboardHistoryEnabled) ?? d.clipboardHistoryEnabled
        detectScreenshots = try c.decodeIfPresent(Bool.self, forKey: .detectScreenshots) ?? d.detectScreenshots
        checkForUpdates = try c.decodeIfPresent(Bool.self, forKey: .checkForUpdates) ?? d.checkForUpdates
        ai = try c.decodeIfPresent(AIConfig.self, forKey: .ai) ?? d.ai
        weather = try c.decodeIfPresent(WeatherConfig.self, forKey: .weather) ?? d.weather
    }

    public static var appSupportDirectory: URL {
        if let custom = ProcessInfo.processInfo.environment["SMOOTH_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Smooth", isDirectory: true)
    }

    public static var configURL: URL {
        appSupportDirectory.appendingPathComponent("config.json")
    }

    public static func load() -> SmoothConfig {
        let url = configURL
        guard let data = try? Data(contentsOf: url),
              let cfg = try? JSONDecoder().decode(SmoothConfig.self, from: data)
        else {
            return SmoothConfig()
        }
        return cfg
    }

    public func save() {
        let dir = Self.appSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            let tmp = Self.configURL.appendingPathExtension("tmp")
            try? data.write(to: tmp, options: .atomic)
            _ = try? FileManager.default.replaceItemAt(Self.configURL, withItemAt: tmp)
        }
    }
}
