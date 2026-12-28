import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif
#if canImport(AppKit)
import AppKit
#endif

/// RGBA color with exact WCAG contrast, HSL conversions, and wallpaper accent extraction
/// ported from Smooth's `crates/shapes/src/color.rs`.
public struct SmoothColor: Equatable, Codable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public static let white = SmoothColor(r: 1, g: 1, b: 1, a: 1)
    public static let black = SmoothColor(r: 0, g: 0, b: 0, a: 1)
    public static let defaultAccent = SmoothColor(hex: 0x8b7cf6)

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
        self.a = alpha
    }

    public func alpha(_ a: Double) -> SmoothColor {
        SmoothColor(r: r, g: g, b: b, a: a)
    }

    public func mix(_ other: SmoothColor, t: Double) -> SmoothColor {
        SmoothColor(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t,
            a: a + (other.a - a) * t
        )
    }

    public var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    public func contrast(with other: SmoothColor) -> Double {
        let l1 = luminance
        let l2 = other.luminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    public var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(r, max(g, b))
        let mn = min(r, min(g, b))
        let l = (mx + mn) / 2.0
        let d = mx - mn
        if d < 1e-5 {
            return (0, 0, l)
        }
        let s = d / max(1.0 - abs(2.0 * l - 1.0), 1e-5)
        let rawH: Double
        if mx == r {
            rawH = ((g - b) / d).truncatingRemainder(dividingBy: 6.0)
        } else if mx == g {
            rawH = (b - r) / d + 2.0
        } else {
            rawH = (r - g) / d + 4.0
        }
        let wrappedH = rawH < 0 ? rawH + 6.0 : rawH
        return (wrappedH * 60.0, min(s, 1.0), l)
    }

    public static func fromHSL(h: Double, s: Double, l: Double) -> SmoothColor {
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let wrappedH = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let hp = wrappedH / 60.0
        let x = c * (1.0 - abs(hp.truncatingRemainder(dividingBy: 2.0) - 1.0))
        let (rr, gg, bb): (Double, Double, Double)
        switch Int(hp) {
        case 0: (rr, gg, bb) = (c, x, 0)
        case 1: (rr, gg, bb) = (x, c, 0)
        case 2: (rr, gg, bb) = (0, c, x)
        case 3: (rr, gg, bb) = (0, x, c)
        case 4: (rr, gg, bb) = (x, 0, c)
        default: (rr, gg, bb) = (c, 0, x)
        }
        let m = l - c / 2.0
        return SmoothColor(r: rr + m, g: gg + m, b: bb + m, a: 1.0)
    }

    public var hexString: String {
        func q(_ v: Double) -> Int { Int((min(max(v, 0.0), 1.0) * 255.0).rounded()) }
        return String(format: "#%02x%02x%02x", q(r), q(g), q(b))
    }

    public static func parseHex(_ str: String) -> SmoothColor? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        return SmoothColor(hex: val)
    }

    /// Extracts dominant vivid hue from RGBA pixel bytes (4 bytes per pixel).
    public static func extractAccent(rgba: [UInt8]) -> SmoothColor? {
        var weights = [Double](repeating: 0, count: 36)
        var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: 36)
        var n: Double = 0

        let count = rgba.count / 4
        for idx in 0..<count {
            let base = idx * 4
            guard rgba[base + 3] > 128 else { continue }
            let c = SmoothColor(
                r: Double(rgba[base]) / 255.0,
                g: Double(rgba[base + 1]) / 255.0,
                b: Double(rgba[base + 2]) / 255.0
            )
            let (h, s, l) = c.hsl
            n += 1.0
            let k = s * pow(max(1.0 - abs(2.0 * l - 1.0), 0.0), 0.7)
            if k < 0.06 { continue }
            let bucket = Int(h / 10.0) % 36
            weights[bucket] += k
            sums[bucket].0 += c.r * k
            sums[bucket].1 += c.g * k
            sums[bucket].2 += c.b * k
        }

        func smoothed(_ i: Int) -> Double {
            weights[i] + 0.6 * (weights[(i + 1) % 36] + weights[(i + 35) % 36])
        }

        guard let best = (0..<36).max(by: { smoothed($0) < smoothed($1) }),
              weights[best] >= n * 0.004,
              weights[best] > 0
        else { return nil }

        let avg = SmoothColor(
            r: sums[best].0 / weights[best],
            g: sums[best].1 / weights[best],
            b: sums[best].2 / weights[best]
        )
        return vivid(avg)
    }

    public static func vivid(_ color: SmoothColor) -> SmoothColor {
        let (h, s, l) = color.hsl
        let clampedS = min(max(s, 0.55), 0.85)
        let clampedL = min(max(l, 0.58), 0.68)
        return readable(fromHSL(h: h, s: clampedS, l: clampedL))
    }

    public static func readable(_ color: SmoothColor) -> SmoothColor {
        var out = color
        let bg = SmoothColor(hex: 0x131318)
        for _ in 0..<8 {
            if out.contrast(with: bg) >= 5.0 { break }
            out = out.mix(.white, t: 0.08)
        }
        return out
    }

    #if canImport(SwiftUI)
    public var swiftUI: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
    #endif

    #if canImport(AppKit)
    public var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
    #endif
}

/// Complete Smooth glass palette derived from wallpaper accent and dark/light mode.
public struct SmoothPalette: Equatable, Sendable {
    public let dark: Bool
    public let text: SmoothColor
    public let dim: SmoothColor
    public let faint: SmoothColor
    public let card: SmoothColor
    public let track: SmoothColor
    public let well: SmoothColor
    public let raised: SmoothColor
    public let glow: SmoothColor
    public let line: SmoothColor
    public let accent: SmoothColor
    public let onAccent: SmoothColor
    public let tintTop: SmoothColor
    public let tintBottom: SmoothColor
    public let solid: SmoothColor
    public let rim: SmoothColor
    public let good: SmoothColor
    public let warn: SmoothColor
    public let bad: SmoothColor

    public static let defaultAccent = SmoothColor(hex: 0x8b7cf6)

    public init(dark: Bool, accent: SmoothColor = defaultAccent, strength: Double = 0.72) {
        self.dark = dark
        let (h, _, _) = accent.hsl
        let s = min(max(strength, 0.30), 0.95)
        let darkInk = SmoothColor(hex: 0x101014)
        let chosenOnAccent = accent.contrast(with: darkInk) >= accent.contrast(with: .white) ? darkInk : .white

        if dark {
            let base = SmoothColor.fromHSL(h: h, s: 0.16, l: 0.075)
            let deep = SmoothColor.fromHSL(h: h, s: 0.20, l: 0.055)
            self.text = SmoothColor(hex: 0xf6f6f8)
            self.dim = SmoothColor.white.alpha(0.66)
            self.faint = SmoothColor.white.alpha(0.42)
            self.card = SmoothColor.white.alpha(0.065)
            self.track = SmoothColor.white.alpha(0.12)
            self.well = SmoothColor.white.alpha(0.065)
            self.raised = SmoothColor.white.alpha(0.17)
            self.glow = SmoothColor.white.alpha(0.065)
            self.line = SmoothColor.white.alpha(0.09)
            self.accent = accent
            self.onAccent = chosenOnAccent
            self.tintTop = base.alpha(s)
            self.tintBottom = deep.alpha(min(s + 0.08, 0.97))
            self.solid = SmoothColor.fromHSL(h: h, s: 0.10, l: 0.09)
            self.rim = SmoothColor.white.alpha(0.16)
            self.good = SmoothColor(hex: 0x4ade80)
            self.warn = SmoothColor(hex: 0xfbbf24)
            self.bad = SmoothColor(hex: 0xf87171)
        } else {
            let lightStrength = 1.0 - (1.0 - s) * 0.62
            let base = SmoothColor.fromHSL(h: h, s: 0.30, l: 0.97)
            var adjustedAccent = accent
            while adjustedAccent.contrast(with: .white) < 4.5 {
                adjustedAccent = adjustedAccent.mix(.black, t: 0.06)
            }
            self.text = SmoothColor(hex: 0x16161a)
            self.dim = SmoothColor.black.alpha(0.62)
            self.faint = SmoothColor.black.alpha(0.44)
            self.card = SmoothColor.white.alpha(0.46)
            self.track = SmoothColor.black.alpha(0.08)
            self.well = SmoothColor.black.alpha(0.055)
            self.raised = SmoothColor.white.alpha(0.88)
            self.glow = SmoothColor.black.alpha(0.045)
            self.line = SmoothColor.black.alpha(0.08)
            self.accent = adjustedAccent
            self.onAccent = .white
            self.tintTop = base.alpha(lightStrength)
            self.tintBottom = base.mix(SmoothColor.fromHSL(h: h, s: 0.35, l: 0.90), t: 0.6)
                .alpha(min(lightStrength + 0.06, 0.97))
            self.solid = SmoothColor.fromHSL(h: h, s: 0.16, l: 0.95)
            self.rim = SmoothColor.white.alpha(0.70)
            self.good = SmoothColor(hex: 0x16a34a)
            self.warn = SmoothColor(hex: 0xb45309)
            self.bad = SmoothColor(hex: 0xdc2626)
        }
    }

    public func loadColor(for value: Double) -> SmoothColor {
        if value > 0.92 { return bad }
        if value > 0.80 { return warn }
        return accent
    }

    public func loadTrack(for value: Double) -> SmoothColor {
        if value > 0.80 {
            return loadColor(for: value).alpha(0.30)
        }
        return track
    }
}
