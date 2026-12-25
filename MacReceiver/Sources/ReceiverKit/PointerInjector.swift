import CoreGraphics
import Foundation
import TrackpadCore

/// Where pointer actions go. Called on the server queue, one action at a time,
/// in the order the engine produced them.
public protocol PointerInjector: AnyObject {
    func perform(_ action: PointerAction)
}

extension PointerAction {
    /// One-line form used after "ACTION " in dry-run output. Deltas are raw
    /// phone points, before the Mac's curve.
    public var logDescription: String {
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        switch self {
        case .move(let dx, let dy): return "move dx=\(f(dx)) dy=\(f(dy))"
        case .scroll(let dx, let dy): return "scroll dx=\(f(dx)) dy=\(f(dy))"
        case .click(let b, let n): return "click \(b.name) count=\(n)"
        case .buttonDown(let b): return "down \(b.name)"
        case .buttonUp(let b): return "up \(b.name)"
        }
    }
}

extension MouseButton {
    public var name: String { self == .left ? "left" : "right" }
}

/// Never posts events. Prints "ACTION <description>" per action when asked to,
/// and always records the actions so tests can read them back.
public final class RecordingInjector: PointerInjector, @unchecked Sendable {
    private let lock = NSLock()
    private var _actions: [PointerAction] = []
    private let printLines: Bool

    public init(printLines: Bool = false) {
        self.printLines = printLines
    }

    public var actions: [PointerAction] {
        lock.lock(); defer { lock.unlock() }
        return _actions
    }

    public func perform(_ action: PointerAction) {
        lock.lock(); _actions.append(action); lock.unlock()
        if printLines { print("ACTION \(action.logDescription)") }
    }
}

/// Prints each action, then hands it on unchanged.
public final class LoggingInjector: PointerInjector {
    private let next: PointerInjector
    private let write: (String) -> Void

    public init(_ next: PointerInjector, write: @escaping (String) -> Void = { print($0); fflush(stdout) }) {
        self.next = next
        self.write = write
    }

    public func perform(_ action: PointerAction) {
        write("ACTION \(action.logDescription)")
        next.perform(action)
    }
}

/// One event to post, as plain data so the mapping from actions to events can
/// be tested without Accessibility and without moving the real cursor.
public enum PlannedEvent: Equatable, Sendable {
    /// `delta` is the curve-applied movement for the event's deltaX/deltaY
    /// fields; it is not reduced by edge clamping, as with a real mouse.
    case mouse(CGEventType, at: CGPoint, button: CGMouseButton, clickState: Int64, delta: CGVector)
    /// Wheel deltas in pixels.
    case scroll(vertical: Int32, horizontal: Int32)
}

/// The pure part of injection: curve, clamping and event choice.
public struct PointerPlanner: Sendable {
    public var held: Set<MouseButton> = []
    /// Wheel events take whole pixels and a slow two-finger drag moves about
    /// one point per sample, so the fraction is carried to the next sample
    /// instead of being rounded away.
    private var scrollRemainder = (vertical: 0.0, horizontal: 0.0)

    public init() {}

    /// Keeps `p` inside the union of the display rectangles (global display
    /// coordinates, origin top-left, as CGEvent uses). A point outside every
    /// display goes to the nearest point of the nearest display, so arrangements
    /// that are not one rectangle (an L shape) never strand the cursor in a gap.
    /// The right and bottom edges are exclusive, so the limit is one point in.
    public static func clamp(_ p: CGPoint, to displays: [CGRect]) -> CGPoint {
        let usable = displays.filter { !$0.isEmpty }
        guard !usable.isEmpty else { return p }
        if usable.contains(where: { p.x >= $0.minX && p.x < $0.maxX && p.y >= $0.minY && p.y < $0.maxY }) { return p }
        var best = p, bestDistance = Double.infinity
        for r in usable {
            let q = CGPoint(x: min(max(p.x, r.minX), r.maxX - 1), y: min(max(p.y, r.minY), r.maxY - 1))
            let d = hypot(q.x - p.x, q.y - p.y)
            if d < bestDistance { best = q; bestDistance = d }
        }
        return best
    }

    public mutating func plan(_ action: PointerAction, cursor: CGPoint, displays: [CGRect],
                              curve: PointerCurve, naturalScrolling: Bool) -> [PlannedEvent] {
        switch action {
        case .move(let dx, let dy):
            let d = curve.apply(dx: dx, dy: dy)
            let target = Self.clamp(CGPoint(x: cursor.x + d.dx, y: cursor.y + d.dy), to: displays)
            let (type, button): (CGEventType, CGMouseButton) =
                held.contains(.left) ? (.leftMouseDragged, .left)
                : held.contains(.right) ? (.rightMouseDragged, .right)
                : (.mouseMoved, .left)
            return [.mouse(type, at: target, button: button, clickState: 0, delta: CGVector(dx: d.dx, dy: d.dy))]
        case .click(let b, let count):
            let (down, up, cg) = Self.types(b)
            let n = Int64(min(max(count, 1), 3))
            return [.mouse(down, at: cursor, button: cg, clickState: n, delta: .zero),
                    .mouse(up, at: cursor, button: cg, clickState: n, delta: .zero)]
        case .buttonDown(let b):
            guard held.insert(b).inserted else { return [] }
            let (down, _, cg) = Self.types(b)
            return [.mouse(down, at: cursor, button: cg, clickState: 1, delta: .zero)]
        case .buttonUp(let b):
            guard held.remove(b) != nil else { return [] }
            let (_, up, cg) = Self.types(b)
            return [.mouse(up, at: cursor, button: cg, clickState: 1, delta: .zero)]
        case .scroll(let dx, let dy):
            let w = curve.wheelPixels(fingerDx: dx, fingerDy: dy, natural: naturalScrolling)
            let v = w.vertical + scrollRemainder.vertical, h = w.horizontal + scrollRemainder.horizontal
            let (vi, hi) = (v.rounded(.towardZero), h.rounded(.towardZero))
            scrollRemainder = (v - vi, h - hi)
            if vi == 0 && hi == 0 { return [] }
            return [.scroll(vertical: Int32(vi), horizontal: Int32(hi))]
        }
    }

    static func types(_ b: MouseButton) -> (down: CGEventType, up: CGEventType, button: CGMouseButton) {
        b == .left ? (.leftMouseDown, .leftMouseUp, .left) : (.rightMouseDown, .rightMouseUp, .right)
    }
}

extension PlannedEvent {
    public func makeEvent(source: CGEventSource? = nil) -> CGEvent? {
        switch self {
        case .mouse(let type, let at, let button, let clickState, let delta):
            guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: button) else { return nil }
            e.setIntegerValueField(.mouseEventClickState, value: clickState)
            if delta != .zero {
                e.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.dx.rounded()))
                e.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.dy.rounded()))
            }
            return e
        case .scroll(let v, let h):
            return CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: v, wheel2: h, wheel3: 0)
        }
    }
}

/// Posts real events at the HID tap. Needs Accessibility; without it macOS
/// drops the events silently, which is why the menu shows the trust state.
public final class CGEventInjector: PointerInjector, @unchecked Sendable {
    private let settings: ReceiverSettings
    private var planner = PointerPlanner()
    private let source = CGEventSource(stateID: .hidSystemState)
    /// Reading the cursor right after posting can return the position from
    /// before the post when events arrive faster than the window server applies
    /// them; then the last target is the truth, or fast strokes would lose motion.
    private var lastPost: (before: CGPoint, after: CGPoint)?

    public init(settings: ReceiverSettings) {
        self.settings = settings
    }

    public func perform(_ action: PointerAction) {
        var cursor = CGEvent(source: nil)?.location ?? .zero
        if let last = lastPost, cursor == last.before { cursor = last.after }
        let events = planner.plan(action, cursor: cursor, displays: Self.activeDisplayBounds(),
                                  curve: settings.curve, naturalScrolling: settings.naturalScrolling)
        for planned in events {
            planned.makeEvent(source: source)?.post(tap: .cghidEventTap)
            if case .mouse(_, let at, _, _, _) = planned, at != cursor { lastPost = (cursor, at) }
        }
    }

    public static func activeDisplayBounds() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }
}
