import TrackpadCore
import XCTest
@testable import Trackpad

final class PairingFlowTests: XCTestCase {
    private var clock: TestClock!
    private var engine: ReceiverEngine<String>!
    private var transport: EngineTransport!
    private var store: MemoryMacStore!
    private var invite: PairingInvite!

    override func setUp() {
        clock = TestClock()
        engine = ReceiverEngine(staticKey: PrivateKey(), paired: [])
        transport = EngineTransport(engine: engine, clock: clock)
        store = MemoryMacStore()
        invite = engine.makeInvite(name: "Studio Mac", host: "192.168.1.20", port: 47832, now: clock.now)
    }

    private func makeFlow(_ invite: PairingInvite) throws -> PairingFlow {
        try PairingFlow(invite: invite, phoneKey: store.key, phoneName: "Test iPhone",
                        transport: transport, store: store, clock: { [clock] in clock!.now })
    }

    private func run(_ flow: PairingFlow, seconds: Double) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            clock.advance(seconds: 0.1)
            flow.tick()
            transport.flush()
        }
    }

    func testApproveOnTheMacStoresTheMacAndLetsThePhoneConnect() throws {
        let flow = try makeFlow(PairingInvite.parse(invite.url)!)
        flow.start()
        XCTAssertEqual(flow.state, .waitingForApproval)
        XCTAssertEqual(transport.opened.map(\.endpoint), [.host("192.168.1.20", 47832)])
        XCTAssertEqual(transport.pairingRequests.map(\.phone.name), ["Test iPhone"])
        XCTAssertNil(store.mac, "nothing is stored before the person clicks Allow")

        run(flow, seconds: 3)
        XCTAssertEqual(flow.state, .waitingForApproval)

        transport.approvePending()
        transport.flush()

        let expected = PairedMac(name: "Studio Mac", host: "192.168.1.20", port: 47832, key: engine.publicKey)
        XCTAssertEqual(flow.state, .paired(expected))
        XCTAssertEqual(store.mac, expected)
        XCTAssertEqual(engine.paired.map(\.key), [store.key.publicKey.rawRepresentation])

        let client = try ConnectionClient(mac: store.mac!, phoneKey: store.key, transport: transport, clock: { [clock] in clock!.now })
        client.start()
        transport.flush()
        XCTAssertEqual(client.state, .connected)
    }

    func testResendsEverySecondUntilTheMacHearsIt() throws {
        let flow = try makeFlow(invite)
        transport.unreachable = true
        flow.start()
        run(flow, seconds: 1.5)
        XCTAssertTrue(transport.pairingRequests.isEmpty)

        transport.unreachable = false
        run(flow, seconds: 1)
        XCTAssertEqual(transport.pairingRequests.count, 1)
        transport.approvePending()
        transport.flush()
        XCTAssertEqual(flow.state, .paired(PairedMac(invite: invite)))
    }

    func testGivesUpWhenTheTokenRunsOut() throws {
        let flow = try makeFlow(invite)
        flow.start()
        run(flow, seconds: PairingInvite.tokenLifetime + 1)
        XCTAssertEqual(flow.state, .expired)
        XCTAssertNil(store.mac)
    }

    func testScannerAcceptsOnlyPairingInvites() {
        var built: [PairingInvite] = []
        let model = PairingModel { [unowned self] inv in
            built.append(inv)
            return try self.makeFlow(inv)
        }
        XCTAssertFalse(model.scanned("https://example.com/pair"))
        XCTAssertFalse(model.scanned("wtrackpad://pair?d=bm90IGpzb24"))
        XCTAssertTrue(built.isEmpty)

        XCTAssertTrue(model.scanned(invite.url))
        XCTAssertEqual(built, [invite])
        XCTAssertFalse(model.scanned(invite.url), "a second scan while pairing is ignored")
        model.stop()
    }

    func testKeychainStoreKeepsPhoneKeyAndMacButNotTheToken() throws {
        let store = KeychainMacStore(service: "dev.wirelesstrackpad.phone.unittest")
        store.forgetMac()
        let key1 = try store.phoneKey()
        let key2 = try store.phoneKey()
        XCTAssertEqual(key1.rawRepresentation, key2.rawRepresentation)

        let mac = PairedMac(invite: invite)
        try store.saveMac(mac)
        XCTAssertEqual(KeychainMacStore(service: "dev.wirelesstrackpad.phone.unittest").loadMac(), mac)
        let encoded = String(decoding: try JSONEncoder().encode(mac), as: UTF8.self)
        XCTAssertFalse(encoded.contains("token"))

        store.forgetMac()
        XCTAssertNil(store.loadMac())
    }
}
