import CryptoKit
import Foundation

public typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
public typealias PublicKey = Curve25519.KeyAgreement.PublicKey

public enum ProtocolError: Error, Equatable {
    case badPacket
    case authenticationFailed
    case replayed
    case unknownSession
    case unknownPeer
    case tokenExpired
    case tokenUsed
}

/// Keys for one connection, one ChaChaPoly key per direction so a counter
/// never repeats a nonce under the same key.
public struct SessionKeys: Sendable {
    public let phoneToMac: SymmetricKey
    public let macToPhone: SymmetricKey
    public let confirm: SymmetricKey
}

public enum Handshake {
    static let info = Data("wireless-trackpad v1 session".utf8)
    static let helloInfo = Data("wireless-trackpad v1 hello".utf8)

    /// Derives the session keys from three Diffie-Hellman results:
    /// ephemeral-ephemeral (forward secrecy), phone ephemeral with Mac static
    /// (only the real Mac can finish) and phone static with Mac ephemeral
    /// (only the paired phone can finish).
    public static func deriveKeys(ee: SharedSecret, es: SharedSecret, se: SharedSecret,
                                  phoneEphemeral: PublicKey, macEphemeral: PublicKey) -> SessionKeys {
        var ikm = Data()
        ee.withUnsafeBytes { ikm.append(contentsOf: $0) }
        es.withUnsafeBytes { ikm.append(contentsOf: $0) }
        se.withUnsafeBytes { ikm.append(contentsOf: $0) }
        let salt = phoneEphemeral.rawRepresentation + macEphemeral.rawRepresentation
        let okm = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm), salt: salt, info: info, outputByteCount: 96)
        let bytes = okm.withUnsafeBytes { Array($0) }
        return SessionKeys(phoneToMac: SymmetricKey(data: bytes[0..<32]),
                           macToPhone: SymmetricKey(data: bytes[32..<64]),
                           confirm: SymmetricKey(data: bytes[64..<96]))
    }

    /// Key that lets the Mac drop a HELLO from anyone but a paired phone
    /// without replying, so the open port reveals nothing.
    public static func helloKey(staticSecret: SharedSecret) -> SymmetricKey {
        staticSecret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: helloInfo, outputByteCount: 32)
    }

    public static func welcomeConfirm(keys: SessionKeys, sessionId: UInt32, phoneEphemeral: PublicKey, macEphemeral: PublicKey) -> [UInt8] {
        var w = ByteWriter()
        w.raw(Array("welcome".utf8)); w.u32(sessionId)
        w.raw(phoneEphemeral.rawRepresentation); w.raw(macEphemeral.rawRepresentation)
        return Array(HMAC<SHA256>.authenticationCode(for: w.bytes, using: keys.confirm))
    }
}

func nonce(_ counter: UInt64) -> ChaChaPoly.Nonce {
    var n = [UInt8](repeating: 0, count: 12)
    withUnsafeBytes(of: counter.littleEndian) { n.replaceSubrange(4..<12, with: $0) }
    return try! ChaChaPoly.Nonce(data: n)
}

func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count { diff |= a[i] ^ b[i] }
    return diff == 0
}
