import CryptoKit
import Foundation

/// What the Mac should do with the pointer. Deltas are raw phone points; the
/// Mac app applies its sensitivity curve and the natural-scroll setting.
public enum PointerAction: Equatable, Sendable {
    case move(dx: Double, dy: Double)
    case scroll(dx: Double, dy: Double)
    case click(MouseButton, count: Int)
    case buttonDown(MouseButton)
    case buttonUp(MouseButton)
}

public struct PairedPhone: Codable, Equatable, Sendable {
    public var key: Data
    public var name: String
    public init(key: Data, name: String) { self.key = key; self.name = name }
}

public struct PairingRequest<Address: Hashable & Sendable>: Equatable, Sendable {
    public var phone: PairedPhone
    public var from: Address
    public init(phone: PairedPhone, from: Address) { self.phone = phone; self.from = from }
}

public enum ReceiverOutput<Address: Hashable & Sendable>: Equatable, Sendable {
    case send([UInt8], to: Address)
    case pairingRequested(PairingRequest<Address>)
    case pointer(PointerAction)
    case connected(PairedPhone)
    case disconnected(PairedPhone)
}

/// The Mac side of the protocol with no sockets or clocks, so every rule can be
/// tested by feeding datagrams and times. Not thread safe; call from one queue.
public final class ReceiverEngine<Address: Hashable & Sendable> {
    public typealias Output = ReceiverOutput<Address>

    public static var buttonReleaseAfter: TimeInterval { 0.5 }

    struct Session {
        var phone: PairedPhone
        var keys: SessionKeys
        var address: Address
        var window = ReplayWindow()
        var sendCounter: UInt64 = 0
        var lastSeen: TimeInterval
        var held: ButtonMask = []
        var lastMove: UInt32?
        var lastScroll: UInt32?
        var lastClick: UInt32?
    }

    private let staticKey: PrivateKey
    public private(set) var paired: [PairedPhone]
    private var sessions: [UInt32: Session] = [:]
    private var invite: (token: [UInt8], expires: TimeInterval, used: Bool)?
    private var pending: [Data: (request: PairingRequest<Address>, token: [UInt8])] = [:]
    private let randomSessionId: () -> UInt32
    private let makeEphemeral: () -> PrivateKey

    public init(staticKey: PrivateKey, paired: [PairedPhone],
                randomSessionId: @escaping () -> UInt32 = { UInt32.random(in: 1...UInt32.max) },
                makeEphemeral: @escaping () -> PrivateKey = { PrivateKey() }) {
        self.staticKey = staticKey
        self.paired = paired
        self.randomSessionId = randomSessionId
        self.makeEphemeral = makeEphemeral
    }

    public var publicKey: Data { staticKey.publicKey.rawRepresentation }
    public var connectedPhones: [PairedPhone] { sessions.values.map(\.phone) }

    /// A fresh invite replaces any earlier one; its token works once, for 120 s.
    public func makeInvite(name: String, host: String, port: UInt16, now: TimeInterval,
                           token: [UInt8] = (0..<16).map { _ in UInt8.random(in: 0...255) }) -> PairingInvite {
        invite = (token, now + PairingInvite.tokenLifetime, false)
        return PairingInvite(name: name, host: host, port: port, key: publicKey, token: Data(token))
    }

    public func handle(_ datagram: [UInt8], from address: Address, now: TimeInterval) -> [Output] {
        guard let first = datagram.first, let type = PacketType(rawValue: first) else { return [] }
        switch type {
        case .pairRequest: return handlePairRequest(datagram, from: address, now: now)
        case .hello: return handleHello(datagram, from: address, now: now)
        case .data: return handleData(datagram, from: address, now: now)
        case .pairAccept, .welcome: return []
        }
    }

    /// The person clicked Allow. Stores the phone and tells it so.
    public func approve(_ request: PairingRequest<Address>) -> [Output] {
        guard let p = pending.removeValue(forKey: request.phone.key) else { return [] }
        paired.removeAll { $0.key == p.request.phone.key }
        paired.append(p.request.phone)
        let accept = PairAccept(proof: PairAccept.proof(token: p.token, phoneStatic: Array(p.request.phone.key)))
        return [.send(accept.encode(), to: p.request.from)]
    }

    public func deny(_ request: PairingRequest<Address>) {
        pending.removeValue(forKey: request.phone.key)
    }

    public func revoke(key: Data) -> [Output] {
        paired.removeAll { $0.key == key }
        var out: [Output] = []
        for (id, s) in sessions where s.phone.key == key { out += end(id) }
        return out
    }

    /// Call often (every 100 ms is plenty). Releases buttons after 500 ms of silence.
    public func tick(now: TimeInterval) -> [Output] {
        var out: [Output] = []
        for (id, s) in sessions where !s.held.isEmpty && now - s.lastSeen >= Self.buttonReleaseAfter {
            out += release(s.held)
            sessions[id]?.held = []
        }
        return out
    }

    private func handlePairRequest(_ b: [UInt8], from address: Address, now: TimeInterval) -> [Output] {
        guard let req = try? PairRequest.decode(b), var inv = invite, !inv.used, now <= inv.expires else { return [] }
        let expected = PairRequest.proof(token: inv.token, phoneStatic: req.phoneStatic, macStatic: Array(publicKey), name: req.name)
        guard constantTimeEqual(expected, req.proof), (try? PublicKey(rawRepresentation: req.phoneStatic)) != nil else { return [] }
        inv.used = true
        invite = inv
        let request = PairingRequest(phone: PairedPhone(key: Data(req.phoneStatic), name: req.name), from: address)
        pending[request.phone.key] = (request, inv.token)
        return [.pairingRequested(request)]
    }

    private func handleHello(_ b: [UInt8], from address: Address, now: TimeInterval) -> [Output] {
        guard let hello = try? Hello.decode(b),
              let phone = paired.first(where: { $0.key == Data(hello.phoneStatic) }),
              let phoneStatic = try? PublicKey(rawRepresentation: hello.phoneStatic),
              let phoneEph = try? PublicKey(rawRepresentation: hello.phoneEphemeral),
              let ss = try? staticKey.sharedSecretFromKeyAgreement(with: phoneStatic)
        else { return [] }
        let expected = Hello.auth(key: Handshake.helloKey(staticSecret: ss), phoneStatic: hello.phoneStatic, phoneEphemeral: hello.phoneEphemeral)
        guard constantTimeEqual(expected, hello.auth) else { return [] }

        var out: [Output] = []
        for (id, s) in sessions where s.phone.key == phone.key { out += end(id, announce: false) }

        let eph = makeEphemeral()
        guard let ee = try? eph.sharedSecretFromKeyAgreement(with: phoneEph),
              let es = try? staticKey.sharedSecretFromKeyAgreement(with: phoneEph),
              let se = try? eph.sharedSecretFromKeyAgreement(with: phoneStatic) else { return out }
        let keys = Handshake.deriveKeys(ee: ee, es: es, se: se, phoneEphemeral: phoneEph, macEphemeral: eph.publicKey)
        var sid = randomSessionId()
        while sessions[sid] != nil || sid == 0 { sid = randomSessionId() }
        sessions[sid] = Session(phone: phone, keys: keys, address: address, lastSeen: now)
        let confirm = Handshake.welcomeConfirm(keys: keys, sessionId: sid, phoneEphemeral: phoneEph, macEphemeral: eph.publicKey)
        out.append(.send(Welcome(sessionId: sid, macEphemeral: Array(eph.publicKey.rawRepresentation), confirm: confirm).encode(), to: address))
        out.append(.connected(phone))
        return out
    }

    private func handleData(_ b: [UInt8], from address: Address, now: TimeInterval) -> [Output] {
        guard let (sid, counter) = try? DataPacket.header(b), var s = sessions[sid], s.window.accepts(counter),
              let frame = try? DataPacket.open(b, key: s.keys.phoneToMac) else { return [] }
        s.window.commit(counter)
        s.lastSeen = now
        s.address = address
        var out: [Output] = []
        switch frame {
        case .input(let r):
            out = apply(r, to: &s)
            sessions[sid] = s
        case .ping(let t):
            s.sendCounter += 1
            sessions[sid] = s
            out.append(.send(DataPacket.seal(.pong(t), sessionId: sid, counter: s.sendCounter, key: s.keys.macToPhone), to: address))
        case .pong:
            sessions[sid] = s
        case .close:
            sessions[sid] = s
            out = end(sid)
        }
        return out
    }

    private func apply(_ r: InputReport, to s: inout Session) -> [Output] {
        var out: [Output] = []
        for m in r.moves where s.lastMove.map({ isNewer(m.id, than: $0) }) ?? true {
            out.append(.pointer(.move(dx: m.pointsX, dy: m.pointsY)))
            s.lastMove = m.id
        }
        for m in r.scrolls where s.lastScroll.map({ isNewer(m.id, than: $0) }) ?? true {
            out.append(.pointer(.scroll(dx: m.pointsX, dy: m.pointsY)))
            s.lastScroll = m.id
        }
        for c in r.clicks where s.lastClick.map({ isNewer(c.id, than: $0) }) ?? true {
            out.append(.pointer(.click(c.button, count: Int(c.count))))
            s.lastClick = c.id
        }
        for (mask, button) in [(ButtonMask.left, MouseButton.left), (.right, .right)] {
            if r.buttons.contains(mask) && !s.held.contains(mask) { out.append(.pointer(.buttonDown(button))) }
            if !r.buttons.contains(mask) && s.held.contains(mask) { out.append(.pointer(.buttonUp(button))) }
        }
        s.held = r.buttons
        return out
    }

    private func end(_ sid: UInt32, announce: Bool = true) -> [Output] {
        guard let s = sessions.removeValue(forKey: sid) else { return [] }
        var out = release(s.held)
        if announce { out.append(.disconnected(s.phone)) }
        return out
    }

    private func release(_ held: ButtonMask) -> [Output] {
        var out: [Output] = []
        if held.contains(.left) { out.append(.pointer(.buttonUp(.left))) }
        if held.contains(.right) { out.append(.pointer(.buttonUp(.right))) }
        return out
    }
}
