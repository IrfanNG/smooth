import Foundation

public struct DiskStats: Equatable, Identifiable, Sendable {
    public var id: String { mountPoint }
    public var name: String
    public var mountPoint: String
    public var freeBytes: UInt64
    public var totalBytes: UInt64

    public init(name: String, mountPoint: String, freeBytes: UInt64, totalBytes: UInt64) {
        self.name = name
        self.mountPoint = mountPoint
        self.freeBytes = freeBytes
        self.totalBytes = totalBytes
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(totalBytes - freeBytes) / Double(totalBytes)
    }
}

public struct BatteryStats: Equatable, Sendable {
    public var hasBattery: Bool = false
    public var percentage: Int = 100
    public var isCharging: Bool = false
    public var isPluggedIn: Bool = false
    public var minutesRemaining: Int? = nil

    public init() {}

    public var formattedRemaining: String? {
        guard let mins = minutesRemaining, mins > 0, mins < 24 * 60 else { return nil }
        let h = mins / 60
        let m = mins % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

public struct SystemStats: Equatable, Sendable {
    public var cpuUsage: Double = 0 // 0...1
    public var cpuHistory: [Double] = Array(repeating: 0, count: 40)
    public var memoryUsedBytes: UInt64 = 0
    public var memoryTotalBytes: UInt64 = 0
    public var disks: [DiskStats] = []
    public var battery: BatteryStats = BatteryStats()

    public init() {}

    public var memoryUsedFraction: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return Double(memoryUsedBytes) / Double(memoryTotalBytes)
    }
}

public struct WeatherForecast: Equatable, Sendable {
    public var city: String
    public var temperatureC: Double
    public var feelsLikeC: Double
    public var windKmh: Double
    public var humidity: Int
    public var weatherCode: Int
    public var isDay: Bool
    public var daily: [DailyForecast]

    public struct DailyForecast: Equatable, Identifiable, Sendable {
        public var id: String { dayName }
        public var dayName: String
        public var minC: Double
        public var maxC: Double
        public var weatherCode: Int

        public init(dayName: String, minC: Double, maxC: Double, weatherCode: Int) {
            self.dayName = dayName
            self.minC = minC
            self.maxC = maxC
            self.weatherCode = weatherCode
        }
    }

    public init(
        city: String,
        temperatureC: Double,
        feelsLikeC: Double,
        windKmh: Double,
        humidity: Int,
        weatherCode: Int,
        isDay: Bool,
        daily: [DailyForecast] = []
    ) {
        self.city = city
        self.temperatureC = temperatureC
        self.feelsLikeC = feelsLikeC
        self.windKmh = windKmh
        self.humidity = humidity
        self.weatherCode = weatherCode
        self.isDay = isDay
        self.daily = daily
    }

    public var symbolName: String {
        Self.sfSymbol(for: weatherCode, isDay: isDay)
    }

    public static func sfSymbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67: return "cloud.rain.fill"
        case 71...77: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.sun.fill"
        }
    }

    public var conditionDescription: String {
        switch weatherCode {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Foggy"
        case 51...57: return "Drizzle"
        case 61...67: return "Rain"
        case 71...77: return "Snow"
        case 80...82: return "Showers"
        case 95...99: return "Thunderstorm"
        default: return "Clear"
        }
    }
}

public struct NowPlayingInfo: Equatable, Sendable {
    public var appName: String
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var positionSeconds: Double
    public var durationSeconds: Double

    public init(
        appName: String,
        title: String,
        artist: String,
        isPlaying: Bool,
        positionSeconds: Double = 0,
        durationSeconds: Double = 0
    ) {
        self.appName = appName
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
    }

    public var progress: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }
}

public enum ByteFormatting {
    public static func short(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 100 {
            return String(format: "%.0f GB", gb)
        } else if gb >= 1 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576.0
        return String(format: "%.0f MB", mb)
    }
}
