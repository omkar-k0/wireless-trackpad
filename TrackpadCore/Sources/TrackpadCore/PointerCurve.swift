import Foundation

/// The single place pointer feel is tuned: the phone sends raw deltas and the
/// Mac multiplies them by `sensitivity`, plus extra gain for fast strokes.
public struct PointerCurve: Codable, Equatable, Sendable {
    public static let sensitivityRange: ClosedRange<Double> = 0.5...4
    public static let accelerationRange: ClosedRange<Double> = 0...2
    public static let scrollRange: ClosedRange<Double> = 0.25...4

    /// Per-sample movement, in phone points, above which acceleration is at full strength.
    static let fastSample: Double = 12

    public var sensitivity: Double
    public var acceleration: Double
    public var scrollSpeed: Double

    public init(sensitivity: Double = 1.5, acceleration: Double = 0.8, scrollSpeed: Double = 1) {
        self.sensitivity = sensitivity.clamped(to: Self.sensitivityRange)
        self.acceleration = acceleration.clamped(to: Self.accelerationRange)
        self.scrollSpeed = scrollSpeed.clamped(to: Self.scrollRange)
    }

    public func apply(dx: Double, dy: Double) -> (dx: Double, dy: Double) {
        let speed = min(hypot(dx, dy) / Self.fastSample, 1)
        let gain = sensitivity * (1 + acceleration * speed)
        return (dx * gain, dy * gain)
    }

    /// Finger movement to scroll-wheel pixels (vertical, horizontal). With
    /// natural scrolling the content follows the finger: a finger moving down
    /// gives a positive wheel delta. macOS does not flip posted wheel events.
    public func wheel(fingerDx: Double, fingerDy: Double, natural: Bool) -> (vertical: Int32, horizontal: Int32) {
        let p = wheelPixels(fingerDx: fingerDx, fingerDy: fingerDy, natural: natural)
        return (Int32(p.vertical.rounded()), Int32(p.horizontal.rounded()))
    }

    /// Unrounded form of `wheel`, for callers that carry the fraction over.
    public func wheelPixels(fingerDx: Double, fingerDy: Double, natural: Bool) -> (vertical: Double, horizontal: Double) {
        let sign: Double = natural ? 1 : -1
        return (fingerDy * scrollSpeed * sign, fingerDx * scrollSpeed * sign)
    }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}
