import Foundation

/// What the pairing window shows about a code's remaining life. Kept apart
/// from the view so the thresholds and the m:ss text have one tested owner.
public struct InviteCountdown: Equatable, Sendable {
    /// Under this many seconds left, the window warns that the code is about to expire.
    public static let warningSeconds: TimeInterval = 20

    public let remaining: TimeInterval
    public let lifetime: TimeInterval

    public init(created: Date?, now: Date, lifetime: TimeInterval) {
        self.lifetime = lifetime
        if let created {
            remaining = min(lifetime, max(0, lifetime - now.timeIntervalSince(created)))
        } else {
            remaining = 0
        }
    }

    /// 1 when the code is new, 0 when it has expired.
    public var fraction: Double { lifetime > 0 ? remaining / lifetime : 0 }

    public var isExpired: Bool { remaining <= 0 }
    public var isWarning: Bool { !isExpired && remaining < Self.warningSeconds }

    /// m:ss, rounded up so the display reads 0:01 until the code is really gone.
    public var text: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
