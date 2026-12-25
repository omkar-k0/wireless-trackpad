import CryptoKit
import Foundation

/// What the Mac's QR code carries. The phone needs nothing else to pair.
public struct PairingInvite: Codable, Equatable, Sendable {
    public static let version = 1
    public static let scheme = "wtrackpad"
    public static let tokenLifetime: TimeInterval = 120

    public var v: Int
    public var name: String
    public var host: String
    public var port: UInt16
    public var key: Data      // Mac static X25519 public key, 32 bytes
    public var token: Data    // one-time, 16 bytes

    public init(name: String, host: String, port: UInt16, key: Data, token: Data) {
        self.v = PairingInvite.version; self.name = name; self.host = host; self.port = port; self.key = key; self.token = token
    }

    public var url: String {
        let json = try! JSONEncoder.sorted.encode(self)
        return "\(PairingInvite.scheme)://pair?d=\(json.base64URL)"
    }

    public static func parse(_ text: String) -> PairingInvite? {
        guard let c = URLComponents(string: text), c.scheme == scheme, c.host == "pair",
              let d = c.queryItems?.first(where: { $0.name == "d" })?.value,
              let data = Data(base64URL: d),
              let invite = try? JSONDecoder().decode(PairingInvite.self, from: data),
              invite.v == version, invite.key.count == 32, invite.token.count == 16, invite.port != 0
        else { return nil }
        return invite
    }
}

extension JSONEncoder {
    static var sorted: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }
}

extension Data {
    public var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public init?(base64URL s: String) {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        self.init(base64Encoded: b)
    }
}
