import Foundation
import Network
import TrackpadCore

/// A peer's UDP address. Wraps NWEndpoint so it satisfies the engine's
/// Hashable & Sendable bound whatever the SDK says about NWEndpoint.
public struct PeerAddress: Hashable, @unchecked Sendable, CustomStringConvertible {
    public let endpoint: NWEndpoint
    public init(_ endpoint: NWEndpoint) { self.endpoint = endpoint }
    public var description: String { "\(endpoint)" }
}

public enum ReceiverEvent: Sendable {
    case listening(port: UInt16)
    case failed(String)
    case pairingRequested(PairingRequest<PeerAddress>)
    case paired(PairedPhone)
    case denied(PairedPhone)
    case revoked(PairedPhone)
    case connected(PairedPhone)
    case disconnected(PairedPhone)
}

/// Called on the server's private queue; hop to the main queue for UI work.
/// Calling back into the server from here is safe: its commands are async.
public protocol ReceiverServerDelegate: AnyObject {
    func receiverServer(_ server: ReceiverServer, didEmit event: ReceiverEvent)
}

public struct ServerConfig: Sendable {
    public static let serviceType = "_wtrackpad._udp"

    /// 0 picks a free port.
    public var port: UInt16
    /// Bonjour name; nil means no Bonjour advertisement (tests).
    public var serviceName: String?
    /// Bind to 127.0.0.1 only (tests), so nothing is exposed to the network.
    public var loopbackOnly: Bool
    /// Approve every pairing request without asking. Test only.
    public var autoApprove: Bool
    public var tickInterval: TimeInterval

    public init(port: UInt16 = ReceiverSettings.defaultPort, serviceName: String? = NetworkInfo.computerName,
                loopbackOnly: Bool = false, autoApprove: Bool = false, tickInterval: TimeInterval = 0.1) {
        self.port = port; self.serviceName = serviceName; self.loopbackOnly = loopbackOnly
        self.autoApprove = autoApprove; self.tickInterval = tickInterval
    }
}

/// UDP front end for `ReceiverEngine`. One serial queue owns the engine, the
/// listener and every connection, so the engine is never touched concurrently.
/// The server only ever sends what the engine returns, so a sender the engine
/// drops (unpaired, bad proof, bad tag) gets no reply at all.
public final class ReceiverServer: @unchecked Sendable {
    /// Per-peer UDP "connections" with no traffic for this long are cancelled;
    /// a live phone pings every second, so only strays are swept.
    static let idleConnectionTimeout: TimeInterval = 30
    static let maxConnections = 64

    public weak var delegate: ReceiverServerDelegate?

    private let queue = DispatchQueue(label: "dev.wirelesstrackpad.receiver.server")
    private let engine: ReceiverEngine<PeerAddress>
    private let injector: PointerInjector
    private let store: ReceiverStore?
    private let clock: () -> TimeInterval
    private var config: ServerConfig
    private var listener: NWListener?
    private var connections: [PeerAddress: (conn: NWConnection, lastActive: TimeInterval)] = [:]
    private var timer: DispatchSourceTimer?
    private var boundPort: UInt16?
    private let ready = DispatchSemaphore(value: 0)

    public init(config: ServerConfig, staticKey: PrivateKey, paired: [PairedPhone], injector: PointerInjector,
                store: ReceiverStore? = nil, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.config = config
        self.engine = ReceiverEngine(staticKey: staticKey, paired: paired)
        self.injector = injector
        self.store = store
        self.clock = clock
    }

    /// Loads the key and paired phones from `store` and saves pairing changes back.
    public convenience init(config: ServerConfig, store: ReceiverStore, injector: PointerInjector) throws {
        self.init(config: config, staticKey: try store.loadOrCreateStaticKey(), paired: store.loadPaired(),
                  injector: injector, store: store)
    }

    // MARK: Lifecycle

    public func start() {
        queue.async { [self] in
            startListener()
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + config.tickInterval, repeating: config.tickInterval, leeway: .milliseconds(10))
            t.setEventHandler { [weak self] in self?.onTick() }
            t.resume()
            timer = t
        }
    }

    /// Blocks until the listener is ready or failed. Returns the bound port.
    @discardableResult
    public func waitUntilListening(timeout: TimeInterval = 5) -> UInt16? {
        guard ready.wait(timeout: .now() + timeout) == .success else { return nil }
        ready.signal()
        return queue.sync { boundPort }
    }

    public func stop() {
        queue.sync {
            timer?.cancel(); timer = nil
            stopListener()
        }
    }

    /// Rebinds to a new port, keeping pairings and the engine. Sessions on the
    /// old port end; phones reconnect through Bonjour.
    public func setPort(_ port: UInt16) {
        queue.async { [self] in
            guard port != config.port else { return }
            config.port = port
            stopListener()
            startListener()
        }
    }

    // MARK: Commands

    public var port: UInt16? { queue.sync { boundPort } }
    public var pairedPhones: [PairedPhone] { queue.sync { engine.paired } }
    public var connectedPhones: [PairedPhone] { queue.sync { engine.connectedPhones } }
    public var publicKey: Data { queue.sync { engine.publicKey } }

    /// Replaces any earlier invite. Uses the bound port, or the configured one
    /// before the listener is ready.
    public func makeInvite(host: String, name: String = NetworkInfo.computerName) -> PairingInvite {
        queue.sync {
            engine.makeInvite(name: name, host: host, port: boundPort ?? config.port, now: clock())
        }
    }

    public func approve(_ request: PairingRequest<PeerAddress>) {
        queue.async { [self] in approveOnQueue(request) }
    }

    public func deny(_ request: PairingRequest<PeerAddress>) {
        queue.async { [self] in
            engine.deny(request)
            emit(.denied(request.phone))
        }
    }

    public func revoke(key: Data) {
        queue.async { [self] in
            guard let phone = engine.paired.first(where: { $0.key == key }) else { return }
            let out = engine.revoke(key: key)
            persist()
            process(out)
            emit(.revoked(phone))
        }
    }

    // MARK: Queue-only

    private func startListener() {
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true
        let port = NWEndpoint.Port(rawValue: config.port) ?? .any
        do {
            let l: NWListener
            if config.loopbackOnly {
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
                l = try NWListener(using: params)
            } else {
                l = try NWListener(using: params, on: port)
            }
            if let name = config.serviceName {
                l.service = NWListener.Service(name: name, type: ServerConfig.serviceType, domain: "local.")
            }
            l.stateUpdateHandler = { [weak self, weak l] state in
                guard let self, let l else { return }
                self.listenerState(state, listener: l)
            }
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            listener = l
            l.start(queue: queue)
        } catch {
            emit(.failed("cannot listen on UDP \(config.port): \(error)"))
            ready.signal()
        }
    }

    private func stopListener() {
        listener?.cancel(); listener = nil
        for (_, c) in connections { c.conn.cancel() }
        connections = [:]
        boundPort = nil
    }

    private func listenerState(_ state: NWListener.State, listener l: NWListener) {
        guard l === listener else { return }
        switch state {
        case .ready:
            boundPort = l.port?.rawValue
            emit(.listening(port: boundPort ?? 0))
            ready.signal()
        case .failed(let error):
            emit(.failed("UDP listener failed on port \(config.port): \(error)"))
            l.cancel()
            listener = nil
            ready.signal()
        default:
            break
        }
    }

    private func accept(_ conn: NWConnection) {
        let addr = PeerAddress(conn.endpoint)
        connections[addr]?.conn.cancel()
        if connections.count >= Self.maxConnections,
           let oldest = connections.min(by: { $0.value.lastActive < $1.value.lastActive })?.key {
            connections.removeValue(forKey: oldest)?.conn.cancel()
        }
        connections[addr] = (conn, clock())
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let self, let conn else { return }
            switch state {
            case .failed, .cancelled:
                if self.connections[addr]?.conn === conn { self.connections.removeValue(forKey: addr) }
            default: break
            }
        }
        conn.start(queue: queue)
        receive(on: conn, from: addr)
    }

    private func receive(on conn: NWConnection, from addr: PeerAddress) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                let now = self.clock()
                self.connections[addr]?.lastActive = now
                self.process(self.engine.handle(Array(data), from: addr, now: now))
            }
            if error == nil, self.connections[addr]?.conn === conn { self.receive(on: conn, from: addr) }
        }
    }

    private func onTick() {
        let now = clock()
        process(engine.tick(now: now))
        for (addr, c) in connections where now - c.lastActive > Self.idleConnectionTimeout {
            connections.removeValue(forKey: addr)
            c.conn.cancel()
        }
    }

    private func approveOnQueue(_ request: PairingRequest<PeerAddress>) {
        let out = engine.approve(request)
        guard !out.isEmpty else { return }
        persist()
        emit(.paired(request.phone))
        process(out)
    }

    private func process(_ outputs: [ReceiverOutput<PeerAddress>]) {
        for o in outputs {
            switch o {
            case .send(let bytes, let to):
                connections[to]?.conn.send(content: Data(bytes), completion: .idempotent)
            case .pointer(let action):
                injector.perform(action)
            case .pairingRequested(let request):
                emit(.pairingRequested(request))
                if config.autoApprove { approveOnQueue(request) }
            case .connected(let phone):
                emit(.connected(phone))
            case .disconnected(let phone):
                emit(.disconnected(phone))
            }
        }
    }

    private func persist() {
        do { try store?.savePaired(engine.paired) } catch { emit(.failed("cannot save paired phones: \(error)")) }
    }

    private func emit(_ e: ReceiverEvent) {
        delegate?.receiverServer(self, didEmit: e)
    }
}
