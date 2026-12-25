/// Phone side: turns gestures into input reports that repeat the last three
/// samples of each kind, so one lost datagram costs nothing.
public struct InputComposer: Sendable {
    private var nextId: UInt32 = 1
    private var moves: [DeltaSample] = []
    private var scrolls: [DeltaSample] = []
    private var clicks: [ClickEvent] = []
    public var buttons: ButtonMask = []

    public init() {}

    public mutating func add(_ g: Gesture) {
        let id = nextId
        nextId &+= 1
        switch g {
        case .move(let dx, let dy): push(&moves, DeltaSample(id: id, points: dx, dy))
        case .scroll(let dx, let dy): push(&scrolls, DeltaSample(id: id, points: dx, dy))
        case .click(let b, let n): push(&clicks, ClickEvent(id: id, button: b, count: UInt8(clamping: n)))
        }
    }

    public var report: InputReport { InputReport(buttons: buttons, moves: moves, scrolls: scrolls, clicks: clicks) }

    /// Starts a new connection with no history, so the Mac does not replay old samples.
    public mutating func reset() { moves = []; scrolls = []; clicks = []; buttons = [] }

    private func push<T>(_ a: inout [T], _ x: T) {
        a.append(x)
        if a.count > InputReport.historyDepth { a.removeFirst(a.count - InputReport.historyDepth) }
    }
}
