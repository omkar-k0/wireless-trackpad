import CryptoKit
import Foundation

/// First byte of every UDP datagram.
public enum PacketType: UInt8, Sendable {
    case pairRequest = 0x01
    case pairAccept = 0x02
    case hello = 0x03
    case welcome = 0x04
    case data = 0x10
}

/// Plaintext handshake messages. Public keys are not secret; each message is
/// bound by an HMAC so only the holder of the right secret can produce it.
public struct PairRequest: Equatable, Sendable {
    public var phoneStatic: [UInt8]   // 32
    public var name: String
    public var proof: [UInt8]         // HMAC-SHA256(token, phoneStatic || macStatic || name)

    public func encode() -> [UInt8] {
        var w = ByteWriter()
        w.u8(PacketType.pairRequest.rawValue); w.raw(phoneStatic)
        let n = Array(name.utf8.prefix(64)); w.u8(UInt8(n.count)); w.raw(n)
        w.raw(proof)
        return w.bytes
    }

    public static func decode(_ b: [UInt8]) throws -> PairRequest {
        var r = ByteReader(b)
        guard try r.u8() == PacketType.pairRequest.rawValue else { throw ProtocolError.badPacket }
        let key = try r.raw(32)
        let name = String(decoding: try r.raw(Int(try r.u8())), as: UTF8.self)
        let proof = try r.raw(32)
        guard r.remaining == 0 else { throw ProtocolError.badPacket }
        return PairRequest(phoneStatic: key, name: name, proof: proof)
    }

    static func proof(token: [UInt8], phoneStatic: [UInt8], macStatic: [UInt8], name: String) -> [UInt8] {
        var w = ByteWriter(); w.raw(Array("pair".utf8)); w.raw(phoneStatic); w.raw(macStatic); w.raw(Array(name.utf8.prefix(64)))
        return Array(HMAC<SHA256>.authenticationCode(for: w.bytes, using: SymmetricKey(data: token)))
    }
}

public struct PairAccept: Equatable, Sendable {
    public var proof: [UInt8] // HMAC-SHA256(token, "accept" || phoneStatic)

    public func encode() -> [UInt8] { [PacketType.pairAccept.rawValue] + proof }

    public static func decode(_ b: [UInt8]) throws -> PairAccept {
        guard b.count == 33, b[0] == PacketType.pairAccept.rawValue else { throw ProtocolError.badPacket }
        return PairAccept(proof: Array(b[1...]))
    }

    static func proof(token: [UInt8], phoneStatic: [UInt8]) -> [UInt8] {
        var w = ByteWriter(); w.raw(Array("accept".utf8)); w.raw(phoneStatic)
        return Array(HMAC<SHA256>.authenticationCode(for: w.bytes, using: SymmetricKey(data: token)))
    }
}

public struct Hello: Equatable, Sendable {
    public var phoneStatic: [UInt8]
    public var phoneEphemeral: [UInt8]
    public var auth: [UInt8] // HMAC(helloKey, phoneStatic || phoneEphemeral)

    public func encode() -> [UInt8] { [PacketType.hello.rawValue] + phoneStatic + phoneEphemeral + auth }

    public static func decode(_ b: [UInt8]) throws -> Hello {
        guard b.count == 97, b[0] == PacketType.hello.rawValue else { throw ProtocolError.badPacket }
        return Hello(phoneStatic: Array(b[1..<33]), phoneEphemeral: Array(b[33..<65]), auth: Array(b[65..<97]))
    }

    static func auth(key: SymmetricKey, phoneStatic: [UInt8], phoneEphemeral: [UInt8]) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: phoneStatic + phoneEphemeral, using: key))
    }
}

public struct Welcome: Equatable, Sendable {
    public var sessionId: UInt32
    public var macEphemeral: [UInt8]
    public var confirm: [UInt8]

    public func encode() -> [UInt8] {
        var w = ByteWriter(); w.u8(PacketType.welcome.rawValue); w.u32(sessionId); w.raw(macEphemeral); w.raw(confirm)
        return w.bytes
    }

    public static func decode(_ b: [UInt8]) throws -> Welcome {
        var r = ByteReader(b)
        guard try r.u8() == PacketType.welcome.rawValue else { throw ProtocolError.badPacket }
        let w = Welcome(sessionId: try r.u32(), macEphemeral: try r.raw(32), confirm: try r.raw(32))
        guard r.remaining == 0 else { throw ProtocolError.badPacket }
        return w
    }
}

/// DATA datagram: type 1 B, session id 4 B, counter 8 B (also the nonce),
/// ChaChaPoly ciphertext, 16 B tag. The 13-byte header is authenticated data.
public enum DataPacket {
    public static let headerSize = 13
    public static let tagSize = 16

    public static func seal(_ frame: Frame, sessionId: UInt32, counter: UInt64, key: SymmetricKey) -> [UInt8] {
        var h = ByteWriter(); h.u8(PacketType.data.rawValue); h.u32(sessionId); h.u64(counter)
        let box = try! ChaChaPoly.seal(frame.encode(), using: key, nonce: nonce(counter), authenticating: h.bytes)
        return h.bytes + Array(box.ciphertext) + Array(box.tag)
    }

    public static func header(_ b: [UInt8]) throws -> (sessionId: UInt32, counter: UInt64) {
        guard b.count >= headerSize + tagSize + 1, b[0] == PacketType.data.rawValue else { throw ProtocolError.badPacket }
        var r = ByteReader(b[1..<headerSize])
        return (try r.u32(), try r.u64())
    }

    public static func open(_ b: [UInt8], key: SymmetricKey) throws -> Frame {
        let (_, counter) = try header(b)
        let body = b[headerSize..<(b.count - tagSize)]
        let tag = b[(b.count - tagSize)...]
        do {
            let box = try ChaChaPoly.SealedBox(nonce: nonce(counter), ciphertext: body, tag: tag)
            let plain = try ChaChaPoly.open(box, using: key, authenticating: b[0..<headerSize])
            return try Frame.decode(Array(plain))
        } catch is WireError {
            throw ProtocolError.badPacket
        } catch {
            throw ProtocolError.authenticationFailed
        }
    }
}
