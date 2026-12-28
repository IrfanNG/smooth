import Foundation

public enum StashKind: String, Codable, CaseIterable, Sendable {
    case text
    case link
    case color
    case image
    case file
}

public enum StashFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case pictures = "Pictures"
    case texts = "Texts"
    case files = "Files"

    public var id: String { rawValue }
}

public struct StashItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: StashKind
    public var title: String
    public var text: String
    public var filePaths: [String]
    public var imagePath: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var hexColor: String?
    public var isPinned: Bool
    public var isScreenshot: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: StashKind,
        title: String,
        text: String = "",
        filePaths: [String] = [],
        imagePath: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        hexColor: String? = nil,
        isPinned: Bool = false,
        isScreenshot: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.text = text
        self.filePaths = filePaths
        self.imagePath = imagePath
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.hexColor = hexColor
        self.isPinned = isPinned
        self.isScreenshot = isScreenshot
        self.createdAt = createdAt
    }

    public func matches(filter: StashFilter, query: String) -> Bool {
        let kindMatch: Bool
        switch filter {
        case .all: kindMatch = true
        case .pictures: kindMatch = (kind == .image)
        case .texts: kindMatch = (kind == .text || kind == .link || kind == .color)
        case .files: kindMatch = (kind == .file)
        }
        guard kindMatch else { return false }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        return title.lowercased().contains(q)
            || text.lowercased().contains(q)
            || filePaths.contains(where: { $0.lowercased().contains(q) })
    }

    public static func classifyText(_ raw: String) -> (kind: StashKind, title: String, hex: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let color = SmoothColor.parseHex(trimmed), trimmed.count <= 7 {
            return (.color, color.hexString, color.hexString)
        }
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           let host = url.host, !host.isEmpty {
            let short = host + (url.path == "/" ? "" : url.path)
            return (.link, short, nil)
        }
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let title = firstLine.count > 72 ? String(firstLine.prefix(72)) + "…" : firstLine
        return (.text, title, nil)
    }
}

/// Port of Smooth's `crates/core/src/codes.rs` one-time login code detector.
public enum OTPCodeFinder {
    private static let hints: [String] = [
        "code", "otp", "one-time", "one time", "passcode", "verification", "verify",
        "login", "log in", "sign in", "sign-in", "2fa", "kod", "código", "codigo",
        "codice", "bestätigung", "код", "doğrulama", "şifre", "mã xác", "验证码",
        "驗證碼", "認証", "確認コード", "인증번호", "인증코드", "tac"
    ]

    public static func find(in text: String) -> String? {
        let low = text.lowercased()
        guard let firstRange = hints.compactMap({ low.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) else {
            return nil
        }
        let hintPos = low.distance(from: low.startIndex, to: firstRange.lowerBound)
        let chars = Array(text)

        struct Tok {
            let start: Int
            let value: String
            var bad: Bool
        }

        var toks: [Tok] = []
        var i = 0
        while i < chars.count {
            if chars[i].isASCII && (chars[i].isLetter || chars[i].isNumber) {
                let s = i
                while i < chars.count && chars[i].isASCII && (chars[i].isLetter || chars[i].isNumber) {
                    i += 1
                }
                let prevBad = s > 0 && "$€£#.,:/+@".contains(chars[s - 1])
                let nextBad = i < chars.count && ":/%@".contains(chars[i])
                let decBad = (i + 1 < chars.count) && ".,".contains(chars[i]) && chars[i + 1].isNumber
                let money = prevBad || nextBad || decBad
                let isColonLabel = s > 0 && chars[s - 1] == ":" && (s < 2 || !chars[s - 2].isNumber)
                toks.append(Tok(start: s, value: String(chars[s..<i]), bad: money && !isColonLabel))
            } else {
                i += 1
            }
        }

        // Ignore 3-part phone numbers like 800-555-0199
        func sep(_ a: Tok, _ b: Tok) -> Character? {
            let end = a.start + a.value.count
            guard b.start == end + 1,
                  a.value.allSatisfy(\.isNumber),
                  b.value.allSatisfy(\.isNumber)
            else { return nil }
            return chars[end]
        }
        if toks.count >= 3 {
            for idx in 2..<toks.count {
                if let first = sep(toks[idx - 2], toks[idx - 1]), first == sep(toks[idx - 1], toks[idx]) {
                    toks[idx - 2].bad = true
                    toks[idx - 1].bad = true
                    toks[idx].bad = true
                }
            }
        }

        var candidates: [(Int, String)] = []
        if toks.count >= 2 {
            for idx in 0..<(toks.count - 1) {
                let a = toks[idx]
                let b = toks[idx + 1]
                if !a.bad, !b.bad,
                   a.value.count == 3, b.value.count == 3,
                   a.value.allSatisfy(\.isNumber), b.value.allSatisfy(\.isNumber),
                   b.start == a.start + 4 {
                    candidates.append((a.start, a.value + b.value))
                }
            }
        }

        func isYear(_ s: String) -> Bool {
            s.count == 4 && s.allSatisfy(\.isNumber) && (s.hasPrefix("19") || s.hasPrefix("20"))
        }

        func isPlausible(_ s: String) -> Bool {
            let digits = s.filter(\.isNumber).count
            if digits == s.count {
                return (4...8).contains(s.count)
            }
            return (6...8).contains(s.count) && digits >= 1 && s.allSatisfy { $0.isUppercase || $0.isNumber }
        }

        for t in toks where !t.bad && isPlausible(t.value) && !isYear(t.value) {
            candidates.append((t.start, t.value))
        }

        return candidates.min { lhs, rhs in
            let lPref = lhs.1.count != 6
            let rPref = rhs.1.count != 6
            if lPref != rPref { return !lPref }
            return abs(lhs.0 - hintPos) < abs(rhs.0 - hintPos)
        }?.1
    }
}
