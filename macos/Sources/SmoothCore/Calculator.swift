import Foundation

/// Exact Swift port of Smooth's `crates/core/src/calc.rs`:
/// supports `2*(3+4)`, `sqrt(2)`, `15% of 80`, `pi`, `e`, `sin/cos/tan/ln/log/abs/round`, and `^`.
public enum SmoothCalculator {
    public static func evaluate(_ src: String) -> Double? {
        var s = src.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("=") { s.removeLast() }
        s = ungroupThousands(s)
        s = s
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: " of ", with: "*", options: .caseInsensitive)

        let hasDigit = s.contains(where: \.isNumber)
        if !hasDigit && !s.lowercased().contains("pi") {
            return nil
        }
        guard hasValidSpacing(s) else { return nil }

        let compact = s.filter { !$0.isWhitespace }
        // A bare number is not a calculation.
        if Double(compact) != nil {
            return nil
        }

        var parser = Parser(chars: Array(compact))
        guard let value = parser.parseSum(),
              parser.index == parser.chars.count,
              value.isFinite
        else { return nil }
        return value
    }

    public static func format(_ v: Double) -> String {
        if v.rounded(.towardZero) == v && abs(v) < 1e15 {
            return String(Int64(v))
        }
        var s = String(format: "%.10f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }

    private static func ungroupThousands(_ input: String) -> String {
        var out = ""
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if chars[i].isNumber || chars[i] == "," || chars[i] == "." {
                let start = i
                while i < chars.count && (chars[i].isNumber || chars[i] == "," || chars[i] == ".") {
                    i += 1
                }
                let token = String(chars[start..<i])
                let parts = token.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
                let whole = String(parts[0])
                let groups = whole.split(separator: ",", omittingEmptySubsequences: false)
                let isGrouped = groups.count >= 2
                    && (1...3).contains(groups[0].count)
                    && !groups[0].hasPrefix("0")
                    && groups.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) }
                if isGrouped {
                    out += whole.replacingOccurrences(of: ",", with: "")
                    if parts.count == 2 { out += "." + parts[1] }
                } else {
                    out += token
                }
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    private static func hasValidSpacing(_ s: String) -> Bool {
        let words = s.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 2 else { return true }
        for idx in 0..<(words.count - 1) {
            let a = words[idx].split(whereSeparator: { !$0.isNumber && $0 != "." }).last.map(String.init) ?? ""
            let b = words[idx + 1].split(whereSeparator: { !$0.isNumber && $0 != "." }).first.map(String.init) ?? ""
            let endsWithNum = words[idx].last.map { $0.isNumber || $0 == "." } ?? false
            let startsWithNum = words[idx + 1].first.map { $0.isNumber || $0 == "." } ?? false
            if endsWithNum && startsWithNum {
                let bWhole = b.split(separator: ".").first.map(String.init) ?? b
                if !(a.count <= 3 && !a.contains(".") && bWhole.count == 3) {
                    return false
                }
            }
        }
        return true
    }

    private struct Parser {
        let chars: [Character]
        var index: Int = 0
        var depth: Int = 0

        var peek: Character? { index < chars.count ? chars[index] : nil }

        mutating func eat(_ c: Character) -> Bool {
            guard peek == c else { return false }
            index += 1
            return true
        }

        mutating func parseSum() -> Double? {
            depth += 1
            guard depth <= 64 else { return nil }
            defer { depth -= 1 }

            guard var v = parseProduct() else { return nil }
            while true {
                if eat("+") {
                    guard let rhs = parseProduct() else { return nil }
                    v += rhs
                } else if eat("-") {
                    guard let rhs = parseProduct() else { return nil }
                    v -= rhs
                } else {
                    return v
                }
            }
        }

        mutating func parseProduct() -> Double? {
            guard var v = parseUnary() else { return nil }
            while true {
                if eat("*") {
                    guard let rhs = parseUnary() else { return nil }
                    v *= rhs
                } else if eat("/") {
                    guard let rhs = parseUnary() else { return nil }
                    v /= rhs
                } else if peek == "(" {
                    guard let rhs = parseUnary() else { return nil }
                    v *= rhs
                } else {
                    return v
                }
            }
        }

        mutating func parseUnary() -> Double? {
            var neg = false
            while let c = peek, c == "-" || c == "+" {
                if c == "-" { neg.toggle() }
                index += 1
            }
            guard let v = parsePower() else { return nil }
            return neg ? -v : v
        }

        mutating func parsePower() -> Double? {
            guard var base = parseAtom() else { return nil }
            while eat("%") {
                base /= 100.0
            }
            if eat("^") {
                depth += 1
                guard depth <= 64, let expVal = parseUnary() else { return nil }
                depth -= 1
                base = pow(base, expVal)
            }
            return base
        }

        mutating func parseAtom() -> Double? {
            if eat("(") {
                guard let v = parseSum(), eat(")") else { return nil }
                return v
            }
            let start = index
            while let c = peek, c.isASCII && (c.isNumber || c == ".") {
                index += 1
            }
            if index > start {
                return Double(String(chars[start..<index]))
            }
            while let c = peek, c.isASCII && c.isLetter {
                index += 1
            }
            let name = String(chars[start..<index]).lowercased()
            if name == "pi" { return Double.pi }
            if name == "e" { return M_E }
            guard !name.isEmpty, eat("("), let arg = parseSum(), eat(")") else { return nil }
            switch name {
            case "sqrt": return sqrt(arg)
            case "sin": return sin(arg)
            case "cos": return cos(arg)
            case "tan": return tan(arg)
            case "ln": return log(arg)
            case "log": return log10(arg)
            case "abs": return abs(arg)
            case "round": return arg.rounded()
            default: return nil
            }
        }
    }
}
