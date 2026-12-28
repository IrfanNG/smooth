import Foundation

public struct TodoItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var isDone: Bool
    public var createdAt: Date

    public init(id: UUID = UUID(), title: String, isDone: Bool = false, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.createdAt = createdAt
    }
}

public struct CalendarEventItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var dayKey: String // yyyy-MM-dd
    public var minutesFromMidnight: Int?
    public var location: String

    public init(id: UUID = UUID(), title: String, dayKey: String, minutesFromMidnight: Int? = nil, location: String = "") {
        self.id = id
        self.title = title
        self.dayKey = dayKey
        self.minutesFromMidnight = minutesFromMidnight
        self.location = location
    }

    public var formattedTime: String {
        guard let mins = minutesFromMidnight else { return "All day" }
        let h = mins / 60
        let m = mins % 60
        return String(format: "%02d:%02d", h, m)
    }

    public static func dayKey(for date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}

/// Natural-language quick-add parser (e.g. "Dentist tomorrow 3pm", "Lunch 13:00").
public enum QuickAddParser {
    public static func parse(_ input: String, referenceDate: Date = Date()) -> CalendarEventItem? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var tokens = trimmed.split(separator: " ").map(String.init)
        var dayOffset = 0
        var minutes: Int?

        let cal = Calendar.current

        // Detect tomorrow / today / esok / hari ini
        if let idx = tokens.firstIndex(where: { ["tomorrow", "esok"].contains($0.lowercased()) }) {
            dayOffset = 1
            tokens.remove(at: idx)
        } else if let idx = tokens.firstIndex(where: { ["today"].contains($0.lowercased()) }) {
            dayOffset = 0
            tokens.remove(at: idx)
        }

        // Detect time token like 13:00, 3pm, 3:30pm, 9am
        for idx in tokens.indices.reversed() {
            if let parsed = parseTimeToken(tokens[idx]) {
                minutes = parsed
                tokens.remove(at: idx)
                if idx > 0, ["at", "pukul"].contains(tokens[idx - 1].lowercased()) {
                    tokens.remove(at: idx - 1)
                }
                break
            }
        }

        let targetDate = cal.date(byAdding: .day, value: dayOffset, to: referenceDate) ?? referenceDate
        let title = tokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        return CalendarEventItem(
            title: title,
            dayKey: CalendarEventItem.dayKey(for: targetDate),
            minutesFromMidnight: minutes
        )
    }

    private static func parseTimeToken(_ raw: String) -> Int? {
        let s = raw.lowercased()
        let isPM = s.hasSuffix("pm")
        let isAM = s.hasSuffix("am")
        let body = (isPM || isAM) ? String(s.dropLast(2)) : s

        if body.contains(":") {
            let parts = body.split(separator: ":")
            guard parts.count == 2, var h = Int(parts[0]), let m = Int(parts[1]), m >= 0, m < 60 else { return nil }
            if isPM && h < 12 { h += 12 }
            if isAM && h == 12 { h = 0 }
            guard h >= 0 && h < 24 else { return nil }
            return h * 60 + m
        } else if isPM || isAM, var h = Int(body), h >= 1, h <= 12 {
            if isPM && h < 12 { h += 12 }
            if isAM && h == 12 { h = 0 }
            return h * 60
        }
        return nil
    }
}

public struct TimerState: Equatable, Sendable {
    public var totalSeconds: Int = 0
    public var remainingSeconds: Int = 0
    public var isRunning: Bool = false
    public var isFocusMode: Bool = false

    public init() {}

    public var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return 1.0 - Double(remainingSeconds) / Double(totalSeconds)
    }

    public var formattedRemaining: String {
        let hrs = remainingSeconds / 3600
        let mins = (remainingSeconds % 3600) / 60
        let secs = remainingSeconds % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}
