import Foundation
import TrackpadCore
@testable import Trackpad

/// A manual clock in whole milliseconds, so 0.1 s steps never drift.
final class TestClock {
    var ms: Int = 1_000_000
    var now: TimeInterval { Double(ms) / 1000 }
    func advance(seconds: Double) { ms += Int((seconds * 1000).rounded()) }
}

/// Stands in for the network and the Mac: every datagram the phone sends goes
/// into a real `ReceiverEngine`; the engine's replies are queued and delivered
/// on `flush()`, never from inside `send`, as the real transport does.
final class EngineTransport: DatagramTransport {
    struct Opened: Equatable { var at: TimeInterval; var endpoint: MacEndpoint }

    let engine: ReceiverEngine<String>
    let clock: TestClock
    var bonjourVisible = false
    /// The Mac is asleep or unreachable: datagrams vanish.
    var unreachable = false
    var autoApprove = false
    /// Paths that lead nowhere, e.g. a Bonjour name that no longer resolves.
    var deadEndpoints: [MacEndpoint] = []

    private(set) var opened: [Opened] = []
    private(set) var actions: [PointerAction] = []
    private(set) var pairingRequests: [PairingRequest<String>] = []
    private(set) var connectedPhones: [PairedPhone] = []
    private(set) var disconnectedPhones: [PairedPhone] = []
    private var inbox: [(FakeLink, [UInt8])] = []

    init(engine: ReceiverEngine<String>, clock: TestClock) {
        self.engine = engine
        self.clock = clock
    }

    func open(_ endpoint: MacEndpoint, onReceive: @escaping ([UInt8]) -> Void) -> DatagramLink {
        opened.append(Opened(at: clock.now, endpoint: endpoint))
        return FakeLink(transport: self, endpoint: endpoint, onReceive: onReceive)
    }

    func isBonjourServiceVisible(named name: String) -> Bool { bonjourVisible }

    func approvePending() {
        let requests = pairingRequests
        pairingRequests = []
        for r in requests { route(engine.approve(r), to: nil) }
    }

    func flush() {
        while !inbox.isEmpty {
            let (link, d) = inbox.removeFirst()
            if !link.cancelled && !unreachable { link.onReceive(d) }
        }
    }

    fileprivate func deliver(_ d: [UInt8], from link: FakeLink) {
        guard !unreachable, !deadEndpoints.contains(link.endpoint) else { return }
        route(engine.handle(d, from: "phone", now: clock.now), to: link)
    }

    private func route(_ outputs: [ReceiverOutput<String>], to link: FakeLink?) {
        for o in outputs {
            switch o {
            case .send(let d, _):
                if let link = link ?? lastLink { inbox.append((link, d)) }
            case .pointer(let a): actions.append(a)
            case .pairingRequested(let r):
                pairingRequests.append(r)
                if autoApprove { approvePending() }
            case .connected(let p): connectedPhones.append(p)
            case .disconnected(let p): disconnectedPhones.append(p)
            }
        }
    }

    fileprivate weak var lastLink: FakeLink?
}

final class FakeLink: DatagramLink {
    private unowned let transport: EngineTransport
    let endpoint: MacEndpoint
    let onReceive: ([UInt8]) -> Void
    private(set) var cancelled = false

    init(transport: EngineTransport, endpoint: MacEndpoint, onReceive: @escaping ([UInt8]) -> Void) {
        self.transport = transport
        self.endpoint = endpoint
        self.onReceive = onReceive
    }

    func send(_ datagram: [UInt8]) {
        guard !cancelled else { return }
        transport.lastLink = self
        transport.deliver(datagram, from: self)
    }

    func cancel() { cancelled = true }
}

/// In-memory stand-in for the Keychain store.
final class MemoryMacStore: MacStore {
    var key = PrivateKey()
    var mac: PairedMac?
    func phoneKey() throws -> PrivateKey { key }
    func loadMac() -> PairedMac? { mac }
    func saveMac(_ mac: PairedMac) throws { self.mac = mac }
    func forgetMac() { mac = nil }
}
