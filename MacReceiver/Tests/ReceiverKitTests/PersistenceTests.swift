import CryptoKit
import Foundation
import ReceiverKit
import TrackpadCore
import XCTest

final class PersistenceTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("rk-store-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func mode(_ url: URL) throws -> Int {
        (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! NSNumber).intValue
    }

    func testStaticKeyIsCreatedPrivatelyAndReloaded() throws {
        let store = ReceiverStore(directory: dir)
        let k1 = try store.loadOrCreateStaticKey()
        XCTAssertEqual(try mode(store.keyURL), 0o600)
        XCTAssertEqual(try mode(dir), 0o700)
        let k2 = try ReceiverStore(directory: dir).loadOrCreateStaticKey()
        XCTAssertEqual(k1.rawRepresentation, k2.rawRepresentation)
    }

    func testCorruptKeyIsAnErrorNotANewKey() throws {
        let store = ReceiverStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: store.keyURL)
        XCTAssertThrowsError(try store.loadOrCreateStaticKey())
    }

    func testPairedPhonesRoundTripWith0600() throws {
        let store = ReceiverStore(directory: dir)
        XCTAssertEqual(store.loadPaired(), [])
        let phones = [PairedPhone(key: Data(repeating: 9, count: 32), name: "A"), PairedPhone(key: Data(repeating: 8, count: 32), name: "B")]
        try store.savePaired(phones)
        XCTAssertEqual(try mode(store.pairedURL), 0o600)
        XCTAssertEqual(ReceiverStore(directory: dir).loadPaired(), phones)
        try store.savePaired([phones[1]])
        XCTAssertEqual(store.loadPaired(), [phones[1]])
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".tmp") }
        XCTAssertEqual(leftovers, [])
    }

    func testSettingsPersistAcrossInstancesAndClampToRange() {
        let suite = "rk-settings-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let s = ReceiverSettings(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(s.curve, PointerCurve())
        XCTAssertEqual(s.port, 47832)
        s.curve = PointerCurve(sensitivity: 2.5, acceleration: 1.2, scrollSpeed: 3)
        s.port = 50000
        let reopened = ReceiverSettings(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reopened.curve, PointerCurve(sensitivity: 2.5, acceleration: 1.2, scrollSpeed: 3))
        XCTAssertEqual(reopened.port, 50000)

        reopened.defaults.set(99.0, forKey: "sensitivity")
        XCTAssertEqual(s.curve.sensitivity, PointerCurve.sensitivityRange.upperBound, "out-of-range values are clamped on read")
    }

    func testNaturalScrollingReadsTheGlobalKeyDefaultingToOn() {
        let suite = "rk-natural-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let d = UserDefaults(suiteName: suite)!
        let s = ReceiverSettings(defaults: d)
        let global = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool
        XCTAssertEqual(s.naturalScrolling, global ?? true)
        d.set(false, forKey: "com.apple.swipescrolldirection")
        XCTAssertFalse(s.naturalScrolling)
        d.set(true, forKey: "com.apple.swipescrolldirection")
        XCTAssertTrue(s.naturalScrolling)
    }
}
