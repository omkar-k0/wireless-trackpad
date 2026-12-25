import Foundation
import Network

enum MacEndpoint: Equatable {
    /// Bonjour service of type `_wtrackpad._udp` in `local.`, named after the Mac.
    case bonjour(name: String)
    case host(String, UInt16)
}

enum Bonjour {
    static let type = "_wtrackpad._udp"
    static let domain = "local."
}

/// One UDP path to the Mac. Datagrams are fire-and-forget.
protocol DatagramLink: AnyObject {
    func send(_ datagram: [UInt8])
    func cancel()
}

/// Opens datagram links. Real and fake implementations call `onReceive` on
/// the main queue (the fake: whenever the test flushes it), never re-entrantly
/// from inside `send`.
protocol DatagramTransport: AnyObject {
    func open(_ endpoint: MacEndpoint, onReceive: @escaping ([UInt8]) -> Void) -> DatagramLink
    /// True once a Bonjour browser has seen the Mac's service, so a Bonjour
    /// attempt can resolve. Feeds `ReconnectPolicy.step(bonjourResolved:)`.
    func isBonjourServiceVisible(named name: String) -> Bool
}

final class NWDatagramTransport: DatagramTransport {
    private let browser: NWBrowser
    private var visible: Set<String> = []

    init() {
        browser = NWBrowser(for: .bonjour(type: Bonjour.type, domain: Bonjour.domain), using: .udp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.visible = Set(results.compactMap {
                if case let .service(name, _, _, _) = $0.endpoint { return name }
                return nil
            })
        }
        browser.start(queue: .main)
    }

    deinit { browser.cancel() }

    func open(_ endpoint: MacEndpoint, onReceive: @escaping ([UInt8]) -> Void) -> DatagramLink {
        NWDatagramLink(endpoint: endpoint, onReceive: onReceive)
    }

    func isBonjourServiceVisible(named name: String) -> Bool { visible.contains(name) }
}

final class NWDatagramLink: DatagramLink {
    private let connection: NWConnection
    private let onReceive: ([UInt8]) -> Void
    private var ready = false
    /// Datagrams sent before the path is ready (Bonjour resolution can take a
    /// moment); flushed once, in order, when it becomes ready.
    private var pending: [[UInt8]] = []

    init(endpoint: MacEndpoint, onReceive: @escaping ([UInt8]) -> Void) {
        let nw: NWEndpoint
        switch endpoint {
        case .bonjour(let name):
            nw = .service(name: name, type: Bonjour.type, domain: Bonjour.domain, interface: nil)
        case .host(let host, let port):
            nw = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 47832)
        }
        let params = NWParameters.udp
        params.serviceClass = .interactiveVoice
        connection = NWConnection(to: nw, using: params)
        self.onReceive = onReceive
        connection.stateUpdateHandler = { [weak self] state in
            // Stdout lines for `devicectl ... --console`: a link stuck in
            // .waiting usually means Local Network permission is missing.
            print("LINK \(endpoint) \(state)")
            guard let self, case .ready = state else { return }
            self.ready = true
            for d in self.pending { self.connection.send(content: Data(d), completion: .idempotent) }
            self.pending = []
        }
        connection.start(queue: .main)
        receive()
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.onReceive([UInt8](data)) }
            if error == nil { self.receive() }
        }
    }

    func send(_ datagram: [UInt8]) {
        if ready {
            connection.send(content: Data(datagram), completion: .idempotent)
        } else if pending.count < 8 {
            pending.append(datagram)
        }
    }

    func cancel() {
        connection.stateUpdateHandler = nil
        connection.cancel()
    }
}
