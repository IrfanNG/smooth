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
        self == .pill || self == .apps || self == .status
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
    public var autoHideMacDock: Bool = false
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
    public var clipboardHistoryEnabled: Bool = true
    public var detectScreenshots: Bool = true
    public var checkForUpdates: Bool = true

    public var ai: AIConfig = AIConfig()
    public var weather: WeatherConfig = WeatherConfig()

    public init() {}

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
