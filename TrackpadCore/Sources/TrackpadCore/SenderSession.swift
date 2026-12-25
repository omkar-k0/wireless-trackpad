import CryptoKit
import Foundation

/// The phone side of the protocol, without sockets. One instance per Mac.
public final class SenderSession {
    public let phoneKey: PrivateKey
    public let macKey: PublicKey

    public private(set) var sessionId: UInt32?
    private var keys: SessionKeys?
    private var ephemeral: PrivateKey?
    private var counter: UInt64 = 0
    private var window = ReplayWindow()

    public init(phoneKey: PrivateKey, macKey: Data) throws {
        self.phoneKey = phoneKey
        self.macKey = try PublicKey(rawRepresentation: macKey)
    }

    public var isEstablished: Bool { keys != nil }

    public func pairRequest(invite: PairingInvite, phoneName: String) -> [UInt8] {
        let pub = Array(phoneKey.publicKey.rawRepresentation)
        let proof = PairRequest.proof(token: Array(invite.token), phoneStatic: pub, macStatic: Array(invite.key), name: phoneName)
        return PairRequest(phoneStatic: pub, name: phoneName, proof: proof).encode()
    }

    public func isPairAccepted(_ b: [UInt8], invite: PairingInvite) -> Bool {
        guard let a = try? PairAccept.decode(b) else { return false }
        return constantTimeEqual(a.proof, PairAccept.proof(token: Array(invite.token), phoneStatic: Array(phoneKey.publicKey.rawRepresentation)))
    }

    /// Starts a new connection; any earlier session is dropped.
    public func hello(ephemeral eph: PrivateKey = PrivateKey()) throws -> [UInt8] {
        keys = nil; sessionId = nil; counter = 0; window = ReplayWindow()
        ephemeral = eph
        let ss = try phoneKey.sharedSecretFromKeyAgreement(with: macKey)
        let s = Array(phoneKey.publicKey.rawRepresentation), e = Array(eph.publicKey.rawRepresentation)
        return Hello(phoneStatic: s, phoneEphemeral: e, auth: Hello.auth(key: Handshake.helloKey(staticSecret: ss), phoneStatic: s, phoneEphemeral: e)).encode()
    }

    public func handleWelcome(_ b: [UInt8]) throws {
        guard let eph = ephemeral else { throw ProtocolError.unknownSession }
        let w = try Welcome.decode(b)
        let macEph = try PublicKey(rawRepresentation: w.macEphemeral)
        let keys = Handshake.deriveKeys(ee: try eph.sharedSecretFromKeyAgreement(with: macEph),
                                        es: try eph.sharedSecretFromKeyAgreement(with: macKey),
                                        se: try phoneKey.sharedSecretFromKeyAgreement(with: macEph),
                                        phoneEphemeral: eph.publicKey, macEphemeral: macEph)
        let expected = Handshake.welcomeConfirm(keys: keys, sessionId: w.sessionId, phoneEphemeral: eph.publicKey, macEphemeral: macEph)
        guard constantTimeEqual(expected, w.confirm) else { throw ProtocolError.authenticationFailed }
        self.keys = keys
        sessionId = w.sessionId
        ephemeral = nil
    }

    public func seal(_ frame: Frame) throws -> [UInt8] {
        guard let keys, let sessionId else { throw ProtocolError.unknownSession }
        counter += 1
        return DataPacket.seal(frame, sessionId: sessionId, counter: counter, key: keys.phoneToMac)
    }

    public func open(_ b: [UInt8]) throws -> Frame {
        guard let keys, let sessionId else { throw ProtocolError.unknownSession }
        let (sid, c) = try DataPacket.header(b)
        guard sid == sessionId else { throw ProtocolError.unknownSession }
        guard window.accepts(c) else { throw ProtocolError.replayed }
        let f = try DataPacket.open(b, key: keys.macToPhone)
        window.commit(c)
        return f
    }
}
