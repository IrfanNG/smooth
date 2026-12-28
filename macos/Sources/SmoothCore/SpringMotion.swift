import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

/// A mass-1 spring ported from Smooth's `crates/motion`.
/// `omega` is the undamped angular frequency in rad/s, `zeta` is the damping ratio.
public struct SmoothSpring: Equatable, Sendable {
    public let omega: Double
    public let zeta: Double

    public init(omega: Double, zeta: Double) {
        self.omega = omega
        self.zeta = zeta
    }

    /// Position and velocity `t` seconds after starting at `x0` with velocity `v0`.
    public func sample(x0: Double, v0: Double, target: Double, t: Double) -> (position: Double, velocity: Double) {
        let w = omega
        let z = zeta
        let d = x0 - target
        if t <= 0 {
            return (x0, v0)
        }
        if abs(z - 1.0) < 1e-3 {
            let c = v0 + w * d
            let e = exp(-w * t)
            let x = target + (d + c * t) * e
            let v = (c - w * (d + c * t)) * e
            return (x, v)
        }
        if z < 1.0 {
            let wd = w * sqrt(1.0 - z * z)
            let e = exp(-z * w * t)
            let b = (v0 + z * w * d) / wd
            let s = sin(wd * t)
            let c = cos(wd * t)
            let x = e * (d * c + b * s)
            let v = -z * w * x + e * wd * (b * c - d * s)
            return (target + x, v)
        }
        let q = w * sqrt(z * z - 1.0)
        let r1 = -z * w + q
        let r2 = -z * w - q
        let c2 = (v0 - r1 * d) / (r2 - r1)
        let c1 = d - c2
        let e1 = exp(r1 * t)
        let e2 = exp(r2 * t)
        return (target + c1 * e1 + c2 * e2, c1 * r1 * e1 + c2 * r2 * e2)
    }

    public func settle(eps: Double = 0.0005) -> Double {
        let decay: Double
        if zeta <= 1.0 {
            decay = zeta * omega
        } else {
            decay = omega * (zeta - sqrt(zeta * zeta - 1.0))
        }
        return -log(eps) / max(decay, 1e-6)
    }

    public func overshoot() -> Double {
        if zeta >= 1.0 { return 0.0 }
        return exp(-zeta * Double.pi / sqrt(1.0 - zeta * zeta))
    }

    /// Approximate SwiftUI response duration (2 * pi / omega).
    public var response: Double {
        (2.0 * Double.pi) / max(omega, 0.01)
    }

    #if canImport(SwiftUI)
    public var swiftUIAnimation: Animation {
        .interpolatingSpring(mass: 1.0, stiffness: omega * omega, damping: 2.0 * zeta * omega)
    }
    #endif
}

public enum MotionStyle: String, Codable, CaseIterable, Sendable {
    case springy
    case calm
}

public enum MotionSpeed: String, Codable, CaseIterable, Sendable {
    case relaxed
    case normal
    case snappy
}

public struct MotionTokens: Equatable, Sendable {
    public var style: MotionStyle
    public var speed: MotionSpeed
    public var reduced: Bool

    public init(style: MotionStyle = .springy, speed: MotionSpeed = .normal, reduced: Bool = false) {
        self.style = style
        self.speed = speed
        self.reduced = reduced
    }

    private var factor: Double {
        switch speed {
        case .relaxed: return 0.72
        case .normal: return 1.0
        case .snappy: return 1.4
        }
    }

    private func spring(_ omega: Double, _ zeta: Double) -> SmoothSpring? {
        guard !reduced else { return nil }
        let z = style == .calm ? 1.0 : zeta
        return SmoothSpring(omega: omega * factor, zeta: z)
    }

    private func time(_ ms: Double) -> Double {
        reduced ? 0 : (ms / 1000.0) / factor
    }

    public var panel: SmoothSpring? { spring(15.0, 0.78) }
    public var retreat: SmoothSpring? { spring(19.0, 1.0) }
    public var follow: SmoothSpring? { spring(22.0, 0.82) }
    public var bounce: SmoothSpring? { spring(25.0, 0.42) }
    public var feedback: SmoothSpring? { spring(32.0, 1.0) }
    public var sink: SmoothSpring? { spring(24.0, 1.0) }

    public func emerge(near: Double) -> SmoothSpring? {
        let clamped = min(max(near, 0.0), 1.0)
        return spring(23.0 + 4.0 * clamped, 0.78 - 0.24 * clamped)
    }

    public var contentIn: Double { time(150.0) }
    public var contentOut: Double { time(80.0) }
    public var popover: Double { time(140.0) }

    #if canImport(SwiftUI)
    public var panelAnimation: Animation? { panel?.swiftUIAnimation }
    public var retreatAnimation: Animation? { retreat?.swiftUIAnimation }
    public var followAnimation: Animation? { follow?.swiftUIAnimation }
    public var feedbackAnimation: Animation? { feedback?.swiftUIAnimation }
    #endif
}
