import Combine
import Foundation
import TrackpadCore

/// Keeps one encrypted session with the paired Mac: HELLO/WELCOME, a PING a
/// second for liveness and latency, input reports, and reconnecting per
/// `ReconnectPolicy` (Bonjour first, QR address as fallback, every 1 s for
/// 5 s, then Retry). Socket- and timer-free: the owner calls `tick()` about
/// every 100 ms and the transport delivers datagrams on the same queue.
final class ConnectionClient: ObservableObject {
    enum State: Equatable {
        case idle
        case connecting
        case connected
        case reconnecting
        /// The reconnect window ran out; the person can press Retry.
        case failed
        case closed
    }

    static let pingInterval: TimeInterval = 1
    /// A held button's report repeats at least this often so the Mac's 500 ms
    /// silence release never fires while a finger is down.
    static let heldResendInterval: TimeInterval = 0.1
    /// Within one attempt, how long the Bonjour path gets before the QR
    /// address is tried. Each new HELLO supersedes the previous one on both
    /// sides, so a late WELCOME for the abandoned path is simply rejected.
    static let fallbackDelay: TimeInterval = 0.5
    static let maxLatencySamples = 300

    @Published private(set) var state: State = .idle
    @Published private(set) var latency: LatencyStats?
    /// Round trips in milliseconds, oldest first, at most `maxLatencySamples`.
    private(set) var latencySamples: [Double] = []

    let mac: PairedMac
    private let session: SenderSession
    private let transport: DatagramTransport
    private let clock: () -> TimeInterval
    private var composer = InputComposer()
    private var link: DatagramLink?
    private var policy: ReconnectPolicy?
    private var fallbackCandidates: [ReconnectPolicy.Candidate] = []
    private var attemptStartedAt: TimeInterval = 0
    private var lastPingAt: TimeInterval = 0
    private var lastPongAt: TimeInterval = 0
    private var lastInputAt: TimeInterval = 0

    /// `clock` is monotonic seconds; ping timestamps are its nanoseconds.
    init(mac: PairedMac, phoneKey: PrivateKey, transport: DatagramTransport, clock: @escaping () -> TimeInterval) throws {
        self.mac = mac
        self.session = try SenderSession(phoneKey: phoneKey, macKey: mac.key)
        self.transport = transport
        self.clock = clock
    }

    var isAttempting: Bool { policy != nil }

    func start() { begin(.connecting) }

    /// The Retry button.
    func retry() { begin(.connecting) }

    /// The app became active or the network path changed: the old path may be
    /// dead even if no pong has been missed yet, so start over unless an
    /// attempt is already running.
    func reconnect() {
        guard policy == nil, state != .idle else { return }
        begin(.reconnecting)
    }

    /// Leaving the pad: tell the Mac so it releases buttons and drops the session now.
    func stop() {
        if state == .connected, let close = try? session.seal(.close) { link?.send(close) }
        link?.cancel()
        link = nil
        policy = nil
        fallbackCandidates = []
        state = .closed
    }

    /// One datagram per touch callback, carrying the composer's full report.
    /// A report holds only the last `InputReport.historyDepth` samples of each
    /// kind, so a callback with more coalesced samples than that is split:
    /// a report goes out before any kind would push an unsent sample out.
    func send(_ gestures: [Gesture]) {
        guard !gestures.isEmpty, state == .connected else { return }
        let now = clock()
        var unsent = (move: 0, scroll: 0, click: 0)
        for g in gestures {
            let full: Bool
            switch g {
            case .move: full = unsent.move == InputReport.historyDepth
            case .scroll: full = unsent.scroll == InputReport.historyDepth
            case .click: full = unsent.click == InputReport.historyDepth
            }
            if full {
                sendReport(at: now)
                unsent = (0, 0, 0)
            }
            composer.add(g)
            switch g {
            case .move: unsent.move += 1
            case .scroll: unsent.scroll += 1
            case .click: unsent.click += 1
            }
        }
        sendReport(at: now)
    }

    func tick() {
        let now = clock()
        if policy != nil { runPolicy(now); return }
        guard state == .connected else { return }
        if now - lastPongAt >= ReconnectPolicy.silenceTimeout { begin(.reconnecting); return }
        if now - lastPingAt >= Self.pingInterval { sendPing(at: now) }
        if !composer.buttons.isEmpty && now - lastInputAt >= Self.heldResendInterval { sendReport(at: now) }
    }

    // MARK: - Connecting

    private func begin(_ s: State) {
        let now = clock()
        link?.cancel()
        link = nil
        policy = ReconnectPolicy(startedAt: now)
        fallbackCandidates = []
        state = s
        runPolicy(now)
    }

    private func runPolicy(_ now: TimeInterval) {
        guard var p = policy else { return }
        let step = p.step(now: now, bonjourResolved: transport.isBonjourServiceVisible(named: mac.name))
        policy = p
        switch step {
        case .attempt(let candidates):
            attemptStartedAt = now
            fallbackCandidates = candidates
            tryNextCandidate()
        case .wait:
            if !fallbackCandidates.isEmpty && now - attemptStartedAt >= Self.fallbackDelay { tryNextCandidate() }
        case .giveUp:
            link?.cancel()
            link = nil
            policy = nil
            fallbackCandidates = []
            state = .failed
        }
    }

    private func tryNextCandidate() {
        guard !fallbackCandidates.isEmpty, let hello = try? session.hello() else { return }
        let endpoint: MacEndpoint
        switch fallbackCandidates.removeFirst() {
        case .bonjour: endpoint = .bonjour(name: mac.name)
        case .qrAddress: endpoint = .host(mac.host, mac.port)
        }
        link?.cancel()
        let newLink = transport.open(endpoint) { [weak self] d in self?.receive(d) }
        link = newLink
        newLink.send(hello)
    }

    // MARK: - Receiving

    private func receive(_ d: [UInt8]) {
        guard let first = d.first, let type = PacketType(rawValue: first) else { return }
        let now = clock()
        switch type {
        case .welcome:
            guard policy != nil, (try? session.handleWelcome(d)) != nil else { return }
            policy = nil
            fallbackCandidates = []
            composer.reset()
            lastPongAt = now
            state = .connected
            sendPing(at: now)
        case .data:
            guard let frame = try? session.open(d) else { return }
            if case .pong(let sent) = frame { recordPong(sentNanos: sent, now: now) }
        case .pairRequest, .pairAccept, .hello:
            break
        }
    }

    private func recordPong(sentNanos: UInt64, now: TimeInterval) {
        lastPongAt = now
        let rttMs = (now - Double(sentNanos) / 1e9) * 1000
        guard rttMs >= 0 else { return }
        latencySamples.append(rttMs)
        if latencySamples.count > Self.maxLatencySamples {
            latencySamples.removeFirst(latencySamples.count - Self.maxLatencySamples)
        }
        latency = LatencyStats(latencySamples)
    }

    // MARK: - Sending

    private func sendPing(at now: TimeInterval) {
        lastPingAt = now
        seal(.ping(UInt64((max(0, now) * 1e9).rounded())))
    }

    private func sendReport(at now: TimeInterval) {
        lastInputAt = now
        seal(.input(composer.report))
    }

    private func seal(_ frame: Frame) {
        guard let d = try? session.seal(frame) else { return }
        link?.send(d)
    }
}
