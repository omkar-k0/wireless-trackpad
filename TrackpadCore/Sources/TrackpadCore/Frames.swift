import Foundation

/// Movement in 1/16 point units, so int16 covers ±2047 pt per sample.
public let wireUnitsPerPoint: Double = 16

public struct ButtonMask: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let left = ButtonMask(rawValue: 1 << 0)
    public static let right = ButtonMask(rawValue: 1 << 1)
}

public enum MouseButton: UInt8, Sendable, Equatable { case left = 0, right = 1 }

/// One relative sample. `id` increases by one per sample on the phone; the Mac
/// applies only ids newer than the last it applied, so a sample repeated in the
/// next packet's history is never counted twice.
public struct DeltaSample: Equatable, Sendable {
    public var id: UInt32
    public var dx: Int16
    public var dy: Int16
    public init(id: UInt32, dx: Int16, dy: Int16) { self.id = id; self.dx = dx; self.dy = dy }

    public init(id: UInt32, points dx: Double, _ dy: Double) {
        self.init(id: id, dx: DeltaSample.toWire(dx), dy: DeltaSample.toWire(dy))
    }

    public var pointsX: Double { Double(dx) / wireUnitsPerPoint }
    public var pointsY: Double { Double(dy) / wireUnitsPerPoint }

    static func toWire(_ p: Double) -> Int16 {
        let v = (p * wireUnitsPerPoint).rounded()
        return Int16(max(Double(Int16.min), min(Double(Int16.max), v)))
    }
}

public struct ClickEvent: Equatable, Sendable {
    public var id: UInt32
    public var button: MouseButton
    /// 1, 2 or 3, sent as the event's click state so macOS sees double and triple clicks.
    public var count: UInt8
    public init(id: UInt32, button: MouseButton, count: UInt8) { self.id = id; self.button = button; self.count = count }
}

/// Every input packet carries the full held-button state and the last few
/// samples of each kind, so one lost packet loses nothing and a lost release
/// cannot leave a button held for longer than the Mac's silence timeout.
public struct InputReport: Equatable, Sendable {
    public static let historyDepth = 3

    public var buttons: ButtonMask
    public var moves: [DeltaSample]
    public var scrolls: [DeltaSample]
    public var clicks: [ClickEvent]

    public init(buttons: ButtonMask = [], moves: [DeltaSample] = [], scrolls: [DeltaSample] = [], clicks: [ClickEvent] = []) {
        self.buttons = buttons; self.moves = moves; self.scrolls = scrolls; self.clicks = clicks
    }
}

public enum Frame: Equatable, Sendable {
    case input(InputReport)
    /// Sender's monotonic clock in nanoseconds, echoed back in `pong`.
    case ping(UInt64)
    case pong(UInt64)
    case close

    enum Kind: UInt8 { case input = 1, ping = 2, pong = 3, close = 4 }

    public func encode() -> [UInt8] {
        var w = ByteWriter()
        switch self {
        case .input(let r):
            w.u8(Kind.input.rawValue)
            w.u8(r.buttons.rawValue)
            Frame.writeSamples(r.moves, into: &w)
            Frame.writeSamples(r.scrolls, into: &w)
            let clicks = r.clicks.suffix(InputReport.historyDepth)
            w.u8(UInt8(clicks.count))
            for c in clicks { w.u32(c.id); w.u8(c.button.rawValue); w.u8(c.count) }
        case .ping(let t): w.u8(Kind.ping.rawValue); w.u64(t)
        case .pong(let t): w.u8(Kind.pong.rawValue); w.u64(t)
        case .close: w.u8(Kind.close.rawValue)
        }
        return w.bytes
    }

    public static func decode<C: Collection>(_ bytes: C) throws -> Frame where C.Element == UInt8 {
        var r = ByteReader(bytes)
        let type = try r.u8()
        let frame: Frame
        switch Kind(rawValue: type) {
        case .input:
            let buttons = ButtonMask(rawValue: try r.u8())
            let moves = try readSamples(&r)
            let scrolls = try readSamples(&r)
            let n = Int(try r.u8())
            guard n <= InputReport.historyDepth else { throw WireError.tooManySamples }
            var clicks: [ClickEvent] = []
            for _ in 0..<n {
                let id = try r.u32()
                let b = try r.u8()
                guard let button = MouseButton(rawValue: b) else { throw WireError.unknownType(b) }
                clicks.append(ClickEvent(id: id, button: button, count: try r.u8()))
            }
            frame = .input(InputReport(buttons: buttons, moves: moves, scrolls: scrolls, clicks: clicks))
        case .ping: frame = .ping(try r.u64())
        case .pong: frame = .pong(try r.u64())
        case .close: frame = .close
        case nil: throw WireError.unknownType(type)
        }
        guard r.remaining == 0 else { throw WireError.trailingBytes }
        return frame
    }

    private static func writeSamples(_ s: [DeltaSample], into w: inout ByteWriter) {
        let tail = s.suffix(InputReport.historyDepth)
        w.u8(UInt8(tail.count))
        for x in tail { w.u32(x.id); w.i16(x.dx); w.i16(x.dy) }
    }

    private static func readSamples(_ r: inout ByteReader) throws -> [DeltaSample] {
        let n = Int(try r.u8())
        guard n <= InputReport.historyDepth else { throw WireError.tooManySamples }
        var out: [DeltaSample] = []
        for _ in 0..<n { out.append(DeltaSample(id: try r.u32(), dx: try r.i16(), dy: try r.i16())) }
        return out
    }
}

/// True when `a` is newer than `b` on a wrapping UInt32 sequence.
@inline(__always)
public func isNewer(_ a: UInt32, than b: UInt32) -> Bool {
    a != b && (a &- b) < 0x8000_0000
}
