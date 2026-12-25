import Foundation
import Security
import TrackpadCore

/// The Mac this phone is paired with. The one-time pairing token is not kept:
/// after pairing, the Mac recognises the phone by its static key alone.
struct PairedMac: Codable, Equatable {
    var name: String
    var host: String
    var port: UInt16
    /// Mac static X25519 public key, 32 bytes.
    var key: Data

    init(name: String, host: String, port: UInt16, key: Data) {
        self.name = name; self.host = host; self.port = port; self.key = key
    }

    init(invite: PairingInvite) {
        self.init(name: invite.name, host: invite.host, port: invite.port, key: invite.key)
    }
}

protocol MacStore: AnyObject {
    /// The phone's long-term X25519 key, created on first use.
    func phoneKey() throws -> PrivateKey
    func loadMac() -> PairedMac?
    func saveMac(_ mac: PairedMac) throws
    func forgetMac()
}

struct KeychainError: Error, Equatable { var status: OSStatus }

/// Keeps the phone key and the paired Mac in this app's own Keychain items,
/// readable only on this device after first unlock.
final class KeychainMacStore: MacStore {
    private let service: String
    private static let keyAccount = "phone-key"
    private static let macAccount = "paired-mac"

    init(service: String = "dev.wirelesstrackpad.phone") {
        self.service = service
    }

    func phoneKey() throws -> PrivateKey {
        if let data = try read(Self.keyAccount), let key = try? PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = PrivateKey()
        try write(key.rawRepresentation, account: Self.keyAccount)
        return key
    }

    func loadMac() -> PairedMac? {
        guard let data = try? read(Self.macAccount) else { return nil }
        return try? JSONDecoder().decode(PairedMac.self, from: data)
    }

    func saveMac(_ mac: PairedMac) throws {
        try write(try JSONEncoder().encode(mac), account: Self.macAccount)
    }

    func forgetMac() {
        SecItemDelete(query(Self.macAccount) as CFDictionary)
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) throws -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return out as? Data
    }

    private func write(_ data: Data, account: String) throws {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}
