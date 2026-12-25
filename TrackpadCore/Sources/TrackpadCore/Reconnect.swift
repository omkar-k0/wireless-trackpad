import Foundation

/// When to try reaching the Mac again after sleep or a network change: Bonjour
/// first, the QR's address as fallback, every 1 s for up to 5 s, then stop and
/// let the person press Retry.
public struct ReconnectPolicy: Equatable, Sendable {
    public enum Candidate: Equatable, Sendable { case bonjour, qrAddress }
    public enum Step: Equatable, Sendable {
        case attempt([Candidate])
        case wait(until: TimeInterval)
        case giveUp
    }

    public static let interval: TimeInterval = 1
    public static let window: TimeInterval = 5
    /// The phone pings once a second; this many seconds without a pong means the link dropped.
    public static let silenceTimeout: TimeInterval = 2.5

    public private(set) var startedAt: TimeInterval
    private var nextAttemptAt: TimeInterval

    public init(startedAt: TimeInterval) {
        self.startedAt = startedAt
        self.nextAttemptAt = startedAt
    }

    public mutating func step(now: TimeInterval, bonjourResolved: Bool) -> Step {
        if now - startedAt > Self.window { return .giveUp }
        guard now >= nextAttemptAt else { return .wait(until: nextAttemptAt) }
        nextAttemptAt += Self.interval
        while nextAttemptAt <= now { nextAttemptAt += Self.interval }
        return .attempt(bonjourResolved ? [.bonjour, .qrAddress] : [.qrAddress])
    }
}

public struct LatencyStats: Equatable, Sendable {
    public var p50: Double, p95: Double, p99: Double, count: Int

    /// Nearest-rank percentiles; nil when there are no samples.
    public init?(_ samples: [Double]) {
        guard !samples.isEmpty else { return nil }
        let s = samples.sorted()
        func pick(_ p: Double) -> Double { s[min(s.count - 1, max(0, Int((Double(s.count) * p).rounded(.up)) - 1))] }
        p50 = pick(0.5); p95 = pick(0.95); p99 = pick(0.99); count = s.count
    }
}
