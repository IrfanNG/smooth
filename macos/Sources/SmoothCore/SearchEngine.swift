import Foundation

public enum SearchEngineChoice: String, Codable, CaseIterable, Sendable {
    case google
    case duckDuckGo
    case bing
    case brave

    public var displayName: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .brave: return "Brave"
        }
    }

    public func searchURL(for query: String) -> String {
        let encoded = SmoothSearch.urlEncode(query)
        switch self {
        case .google: return "https://www.google.com/search?q=\(encoded)"
        case .duckDuckGo: return "https://duckduckgo.com/?q=\(encoded)"
        case .bing: return "https://www.bing.com/search?q=\(encoded)"
        case .brave: return "https://search.brave.com/search?q=\(encoded)"
        }
    }
}

public enum SmoothCommand: Equatable, Sendable {
    case startTimer(minutes: Int, focus: Bool)
    case setDarkMode(Bool)
    case takeScreenshot
    case pickColor
    case lockScreen
    case openClipboard
    case openQuickSettings
    case openAILimits
    case openSettings

    public var title: String {
        switch self {
        case .startTimer(let m, let focus): return focus ? "Start Focus \(m) min" : "Start \(m) min timer"
        case .setDarkMode(let dark): return dark ? "Switch to Dark Mode" : "Switch to Light Mode"
        case .takeScreenshot: return "Take Screenshot"
        case .pickColor: return "Colour Picker"
        case .lockScreen: return "Sleep Display / Lock"
        case .openClipboard: return "Open Clipboard Stash"
        case .openQuickSettings: return "Open Quick Settings"
        case .openAILimits: return "Open AI Plan Limits"
        case .openSettings: return "Open Smooth Settings"
        }
    }

    public var symbolName: String {
        switch self {
        case .startTimer(_, let focus): return focus ? "scope" : "timer"
        case .setDarkMode(let dark): return dark ? "moon.fill" : "sun.max.fill"
        case .takeScreenshot: return "camera.viewfinder"
        case .pickColor: return "eyedropper"
        case .lockScreen: return "lock.fill"
        case .openClipboard: return "doc.on.clipboard"
        case .openQuickSettings: return "slider.horizontal.3"
        case .openAILimits: return "sparkles"
        case .openSettings: return "gearshape.fill"
        }
    }
}

/// Port of Smooth's `crates/core/src/search.rs`:
/// accent-blind fuzzy ranking, initials matching (`vsc` → Visual Studio Code),
/// web shortcuts (`yt`, `gh`, `wiki`, `maps`, `so`, `crates`), URL detection, and built-in commands.
public enum SmoothSearch {
    public static func fold(_ c: Character) -> Character {
        let folded = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return folded.first ?? c
    }

    public static func score(query: String, name: String) -> Int? {
        let orig = Array(name)
        let low = orig.map(fold)
        guard !low.isEmpty else { return nil }

        func isWordStart(_ i: Int) -> Bool {
            if i == 0 { return true }
            let prev = orig[i - 1]
            let curr = orig[i]
            if !low[i - 1].isLetter && !low[i - 1].isNumber { return true }
            if curr.isUppercase && prev.isLowercase { return true }
            if curr.isNumber && !prev.isNumber { return true }
            return false
        }

        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }

        var total = 0
        for w in words {
            let q = Array(w).map(fold)
            guard let s = wordScore(q: q, low: low, isWordStart: isWordStart) else { return nil }
            total += s
        }
        return total - low.count / 4
    }

    private static func wordScore(q: [Character], low: [Character], isWordStart: (Int) -> Bool) -> Int? {
        let n = q.count
        guard n > 0, n <= low.count else { return nil }

        var best: Int? = nil
        for i in 0...(low.count - n) {
            if Array(low[i..<(i + n)]) == q {
                let base: Int
                if i == 0 && n == low.count {
                    base = 1000
                } else if i == 0 {
                    base = 800
                } else if isWordStart(i) {
                    base = 600
                } else {
                    base = 300 - min(i, 40)
                }
                let candidate = base + n * 4
                best = max(best ?? Int.min, candidate)
            }
        }
        if let best { return best }

        // Initials match (e.g. "vsc" -> "Visual Studio Code")
        let initials = (0..<low.count).filter { (low[$0].isLetter || low[$0].isNumber) && isWordStart($0) }.map { low[$0] }
        if n >= 2 && initials.count >= n && Array(initials[0..<n]) == q {
            return 500 + n * 4
        }

        // Subsequence starting at a word boundary with bounded gaps
        guard n >= 3 else { return nil }
        var fuzzyBest: Int? = nil
        for s in 0..<low.count where low[s] == q[0] && isWordStart(s) {
            var at = s
            var gaps = 0
            var matched = true
            for c in q.dropFirst() {
                if let next = low[(at + 1)...].firstIndex(of: c) {
                    gaps += (next - at - 1)
                    at = next
                } else {
                    matched = false
                    break
                }
            }
            if matched && gaps <= n {
                fuzzyBest = max(fuzzyBest ?? Int.min, 200 - gaps * 15)
            }
        }
        return fuzzyBest
    }

    public static func webShortcut(for query: String) -> (name: String, url: String)? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = trimmed.firstIndex(of: " ") else { return nil }
        let key = trimmed[..<space].lowercased()
        let rest = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }

        let encoded = urlEncode(rest)
        switch key {
        case "yt": return ("YouTube", "https://www.youtube.com/results?search_query=\(encoded)")
        case "gh": return ("GitHub", "https://github.com/search?q=\(encoded)")
        case "wiki", "w": return ("Wikipedia", "https://en.wikipedia.org/w/index.php?search=\(encoded)")
        case "maps": return ("Google Maps", "https://www.google.com/maps/search/\(encoded)")
        case "so": return ("Stack Overflow", "https://stackoverflow.com/search?q=\(encoded)")
        case "crates": return ("crates.io", "https://crates.io/search?q=\(encoded)")
        case "g": return ("Google", "https://www.google.com/search?q=\(encoded)")
        case "ddg": return ("DuckDuckGo", "https://duckduckgo.com/?q=\(encoded)")
        default: return nil
        }
    }

    public static func detectURL(in query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !q.contains(where: \.isWhitespace) else { return nil }
        let lower = q.lowercased()
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
            return q.count > 10 ? q : nil
        }
        let hostPart = q.split(whereSeparator: { "/?#".contains($0) }).first.map(String.init) ?? ""
        let hostPort = hostPart.split(separator: ":", maxSplits: 1)
        let host = String(hostPort[0])
        if hostPort.count == 2 {
            guard UInt16(hostPort[1]) != nil else { return nil }
        }
        guard host.contains("."), !host.hasPrefix("."), !host.contains("@"),
              let tld = host.split(separator: ".").last?.lowercased()
        else { return nil }
        let knownTLDs: Set<String> = [
            "com", "org", "net", "io", "dev", "my", "sg", "eu", "de", "uk",
            "app", "ai", "gg", "tv", "me", "co", "gov", "edu", "xyz", "rs", "pl"
        ]
        return knownTLDs.contains(tld) ? "https://\(q)" : nil
    }

    public static func parseCommand(_ query: String) -> SmoothCommand? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = parts.first else { return nil }

        if first == "timer" || first == "focus" {
            let isFocus = (first == "focus")
            if parts.count >= 2, let mins = Int(parts[1]), mins > 0, mins <= 480 {
                return .startTimer(minutes: mins, focus: isFocus)
            }
            if parts.count == 1 {
                return .startTimer(minutes: isFocus ? 25 : 10, focus: isFocus)
            }
        }
        switch trimmed {
        case "dark", "dark mode": return .setDarkMode(true)
        case "light", "light mode": return .setDarkMode(false)
        case "screenshot", "shot": return .takeScreenshot
        case "color", "colour", "color picker", "colour picker": return .pickColor
        case "lock", "sleep": return .lockScreen
        case "clipboard", "clips", "stash": return .openClipboard
        case "quick", "quick settings": return .openQuickSettings
        case "ai", "limits", "ai limits": return .openAILimits
        case "settings", "preferences": return .openSettings
        default: return nil
        }
    }

    public static func urlEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
