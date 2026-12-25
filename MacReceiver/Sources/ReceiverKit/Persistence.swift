import CryptoKit
import Foundation
import TrackpadCore

/// The Mac's static X25519 key and the paired-phone list, kept as plain files
/// readable only by this user (0600 in a 0700 folder). Deliberately not the
/// Keychain: an unsigned or ad-hoc signed build gets a new code identity on
/// every rebuild, and Keychain ACLs would then prompt or deny on each launch.
public final class ReceiverStore: @unchecked Sendable {
    public enum StoreError: Error, Equatable {
        case corruptKey(String)
        case io(String)
    }

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WirelessTrackpad", isDirectory: true)
    }

    public let directory: URL
    public var keyURL: URL { directory.appendingPathComponent("mac-static-key.bin") }
    public var pairedURL: URL { directory.appendingPathComponent("paired-phones.json") }

    public init(directory: URL = ReceiverStore.defaultDirectory) {
        self.directory = directory
    }

    /// A corrupt key file is an error, not a reason to make a new key: a new key
    /// would silently unpair every phone.
    public func loadOrCreateStaticKey() throws -> PrivateKey {
        if let data = FileManager.default.contents(atPath: keyURL.path) {
            do { return try PrivateKey(rawRepresentation: data) } catch {
                throw StoreError.corruptKey(keyURL.path)
            }
        }
        let key = PrivateKey()
        try writePrivately(key.rawRepresentation, to: keyURL)
        return key
    }

    public func loadPaired() -> [PairedPhone] {
        guard let data = FileManager.default.contents(atPath: pairedURL.path) else { return [] }
        return (try? JSONDecoder().decode([PairedPhone].self, from: data)) ?? []
    }

    public func savePaired(_ phones: [PairedPhone]) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try writePrivately(try enc.encode(phones), to: pairedURL)
    }

    /// Creates the temp file with mode 0600 from the start (O_EXCL), then renames
    /// it into place, so the secret is never on disk with wider permissions.
    private func writePrivately(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let tmp = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw StoreError.io("open \(tmp.path): errno \(errno)") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            var off = 0
            while off < buf.count {
                let n = write(fd, buf.baseAddress! + off, buf.count - off)
                if n <= 0 { return false }
                off += n
            }
            return fsync(fd) == 0
        }
        close(fd)
        guard ok, rename(tmp.path, url.path) == 0 else {
            unlink(tmp.path)
            throw StoreError.io("write \(url.path): errno \(errno)")
        }
    }
}

/// Curve settings and port, in UserDefaults. Every read goes to UserDefaults
/// (which caches in memory), so a slider change or a `defaults write` applies
/// to the very next pointer event with no restart.
public final class ReceiverSettings: @unchecked Sendable {
    public static let defaultPort: UInt16 = 47832
    static let sensitivityKey = "sensitivity"
    static let accelerationKey = "acceleration"
    static let scrollSpeedKey = "scrollSpeed"
    static let portKey = "port"
    static let naturalScrollKey = "com.apple.swipescrolldirection"

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var curve: PointerCurve {
        get {
            let d = PointerCurve()
            return PointerCurve(sensitivity: double(Self.sensitivityKey) ?? d.sensitivity,
                                acceleration: double(Self.accelerationKey) ?? d.acceleration,
                                scrollSpeed: double(Self.scrollSpeedKey) ?? d.scrollSpeed)
        }
        set {
            // Round-trip through init so stored values are always in range.
            let c = PointerCurve(sensitivity: newValue.sensitivity, acceleration: newValue.acceleration, scrollSpeed: newValue.scrollSpeed)
            defaults.set(c.sensitivity, forKey: Self.sensitivityKey)
            defaults.set(c.acceleration, forKey: Self.accelerationKey)
            defaults.set(c.scrollSpeed, forKey: Self.scrollSpeedKey)
        }
    }

    public var port: UInt16 {
        get {
            let v = defaults.integer(forKey: Self.portKey)
            return (1...65535).contains(v) ? UInt16(v) : Self.defaultPort
        }
        set { defaults.set(Int(newValue), forKey: Self.portKey) }
    }

    /// The system "Natural scrolling" switch lives in the global domain, which
    /// every UserDefaults searches. Absent means the macOS default, on.
    public var naturalScrolling: Bool {
        defaults.object(forKey: Self.naturalScrollKey) as? Bool ?? true
    }

    private func double(_ key: String) -> Double? {
        (defaults.object(forKey: key) as? NSNumber)?.doubleValue
    }
}
