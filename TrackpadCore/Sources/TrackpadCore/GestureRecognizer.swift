import Foundation

public enum TouchPhase: String, Codable, Sendable { case began, moved, ended, cancelled }

/// One touch sample in pad points (y grows downward, as in UIKit). The phone
/// feeds every coalesced sample and never predicted ones: a predicted move
/// would become a real cursor move that cannot be taken back.
public struct TouchSample: Codable, Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    public var phase: TouchPhase
    public var t: TimeInterval
    public init(id: Int, x: Double, y: Double, phase: TouchPhase, t: TimeInterval) {
        self.id = id; self.x = x; self.y = y; self.phase = phase; self.t = t
    }
}

public enum Gesture: Equatable, Sendable {
    case move(dx: Double, dy: Double)
    /// Raw finger movement; the Mac maps it to wheel deltas.
    case scroll(dx: Double, dy: Double)
    case click(MouseButton, count: Int)
}

public struct GestureSettings: Equatable, Sendable {
    /// A tap fires on lift if the finger moved less than this, in points.
    public var tapSlop: Double = 8
    public var tapMaxDuration: TimeInterval = 0.25
    /// The next tap within this time and distance raises the click count (1, 2, 3).
    public var multiTapInterval: TimeInterval = 0.5
    public var multiTapDistance: Double = 30
    /// Touches that start this close to an edge are ignored.
    public var edgeMargin: Double = 20
    public init() {}
}

/// Turns touches into P0 gestures: one-finger drag moves, taps click with
/// count 1-3, a two-finger tap right-clicks, a two-finger drag scrolls.
/// Clicks fire on lift with no waiting, so a click cannot be cancelled.
public struct GestureRecognizer: Sendable {
    enum Mode: Equatable { case idle, one, two, ignored }

    struct Touch { var start: (x: Double, y: Double); var last: (x: Double, y: Double) }

    public var settings: GestureSettings
    public var bounds: (width: Double, height: Double)

    private var mode: Mode = .idle
    private var touches: [Int: Touch] = [:]
    private var ignored: Set<Int> = []
    private var gestureStart: TimeInterval = 0
    private var travel: Double = 0
    private var maxFingers = 0
    private var centroid: (x: Double, y: Double)?
    private var lastTap: (t: TimeInterval, x: Double, y: Double, count: Int)?

    public init(width: Double, height: Double, settings: GestureSettings = GestureSettings()) {
        self.bounds = (width, height)
        self.settings = settings
    }

    public mutating func feed(_ s: TouchSample) -> [Gesture] {
        switch s.phase {
        case .began: return began(s)
        case .moved: return moved(s)
        case .ended: return lifted(s, cancelled: false)
        case .cancelled: return lifted(s, cancelled: true)
        }
    }

    public mutating func feed(_ samples: [TouchSample]) -> [Gesture] {
        samples.flatMap { feed($0) }
    }

    private func inMargin(_ s: TouchSample) -> Bool {
        let m = settings.edgeMargin
        return s.x < m || s.y < m || s.x > bounds.width - m || s.y > bounds.height - m
    }

    private mutating func began(_ s: TouchSample) -> [Gesture] {
        if touches.isEmpty && inMargin(s) { ignored.insert(s.id); return [] }
        touches[s.id] = Touch(start: (s.x, s.y), last: (s.x, s.y))
        maxFingers = max(maxFingers, touches.count)
        switch touches.count {
        case 1:
            mode = .one; gestureStart = s.t; travel = 0
        case 2:
            mode = .two; centroid = currentCentroid()
        default:
            mode = .ignored
        }
        return []
    }

    private mutating func moved(_ s: TouchSample) -> [Gesture] {
        guard var t = touches[s.id] else { return [] }
        let dx = s.x - t.last.x, dy = s.y - t.last.y
        t.last = (s.x, s.y)
        touches[s.id] = t
        travel = max(travel, hypot(s.x - t.start.x, s.y - t.start.y))
        switch mode {
        case .one:
            return dx == 0 && dy == 0 ? [] : [.move(dx: dx, dy: dy)]
        case .two:
            guard touches.count == 2, let old = centroid else { return [] }
            let c = currentCentroid()
            centroid = c
            let sx = c.x - old.x, sy = c.y - old.y
            return sx == 0 && sy == 0 ? [] : [.scroll(dx: sx, dy: sy)]
        case .idle, .ignored:
            return []
        }
    }

    private mutating func lifted(_ s: TouchSample, cancelled: Bool) -> [Gesture] {
        if ignored.remove(s.id) != nil { return [] }
        guard touches.removeValue(forKey: s.id) != nil else { return [] }
        if touches.count == 1 && mode == .two { centroid = nil }
        guard touches.isEmpty else { return [] }

        defer { mode = .idle; maxFingers = 0; centroid = nil }
        let isTap = !cancelled && travel < settings.tapSlop && s.t - gestureStart <= settings.tapMaxDuration
        guard isTap else { return [] }
        switch (mode, maxFingers) {
        case (.one, 1):
            var count = 1
            if let last = lastTap, s.t - last.t <= settings.multiTapInterval,
               hypot(s.x - last.x, s.y - last.y) <= settings.multiTapDistance, last.count < 3 {
                count = last.count + 1
            }
            lastTap = (s.t, s.x, s.y, count)
            return [.click(.left, count: count)]
        case (.two, 2):
            lastTap = nil
            return [.click(.right, count: 1)]
        default:
            return []
        }
    }

    private func currentCentroid() -> (x: Double, y: Double) {
        let n = Double(touches.count)
        let sx = touches.values.reduce(0) { $0 + $1.last.x }, sy = touches.values.reduce(0) { $0 + $1.last.y }
        return (sx / n, sy / n)
    }
}
