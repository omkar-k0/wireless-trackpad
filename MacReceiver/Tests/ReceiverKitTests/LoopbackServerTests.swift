import CryptoKit
import Foundation
import ReceiverKit
import TrackpadCore
import XCTest

/// Drives the real UDP server over 127.0.0.1 the way a phone would.
final class LoopbackServerTests: XCTestCase {
    final class EventLog: ReceiverServerDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var _events: [ReceiverEvent] = []
        var events: [ReceiverEvent] { lock.lock(); defer { lock.unlock() }; return _events }
        func receiverServer(_ server: ReceiverServer, didEmit event: ReceiverEvent) {
            lock.lock(); _events.append(event); lock.unlock()
        }
    }

    struct Harness {
        let server: ReceiverServer
        let injector: RecordingInjector
        let events: EventLog
        let store: ReceiverStore
        let port: UInt16
    }

    private var harnesses: [Harness] = []
    private var tempDirs: [URL] = []

    override func tearDown() {
        harnesses.forEach { $0.server.stop() }
        tempDirs.forEach { try? FileManager.default.removeItem(at: $0) }
        super.tearDown()
    }

    private func startServer(autoApprove: Bool = true) throws -> Harness {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rk-\(UUID().uuidString)")
        tempDirs.append(dir)
        let store = ReceiverStore(directory: dir)
        let injector = RecordingInjector()
        let events = EventLog()
        let server = try ReceiverServer(config: ServerConfig(port: 0, serviceName: nil, loopbackOnly: true, autoApprove: autoApprove),
                                        store: store, injector: injector)
        server.delegate = events
        server.start()
        let port = try XCTUnwrap(server.waitUntilListening(timeout: 5))
        XCTAssertNotEqual(port, 0)
        let h = Harness(server: server, injector: injector, events: events, store: store, port: port)
        harnesses.append(h)
        return h
    }

    /// Pairs and handshakes a fresh phone; returns its socket and session.
    private func connectPhone(_ h: Harness, name: String = "Test Phone") throws -> (PlainUDPSocket, SenderSession) {
        let invite = h.server.makeInvite(host: "127.0.0.1", name: "Test Mac")
        XCTAssertEqual(invite.port, h.port)
        let socket = try PlainUDPSocket(host: "127.0.0.1", port: h.port)
        let phone = try SenderSession(phoneKey: PrivateKey(), macKey: invite.key)
        try socket.send(phone.pairRequest(invite: invite, phoneName: name))
        let accept = try XCTUnwrap(socket.receive(timeout: 2), "no PAIR-ACCEPT")
        XCTAssertTrue(phone.isPairAccepted(accept, invite: invite))
        try socket.send(phone.hello())
        let welcome = try XCTUnwrap(socket.receive(timeout: 2), "no WELCOME")
        try phone.handleWelcome(welcome)
        XCTAssertTrue(phone.isEstablished)
        return (socket, phone)
    }

    private func waitFor(_ timeout: TimeInterval = 2, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            usleep(5_000)
        }
        return condition()
    }

    func testPairHandshakeMovesClicksScrollAndPing() throws {
        let h = try startServer()
        let (socket, phone) = try connectPhone(h)
        XCTAssertEqual(h.store.loadPaired().map(\.name), ["Test Phone"], "approval is persisted")
        XCTAssertTrue(waitFor { h.server.connectedPhones.count == 1 })

        var composer = InputComposer()
        let gestures: [Gesture] = [
            .move(dx: 3, dy: -1.5), .move(dx: 2.25, dy: 0.5), .move(dx: -4, dy: 1),
            .move(dx: 0.0625, dy: 8),
            .click(.left, count: 1), .click(.left, count: 2),
            .scroll(dx: 0, dy: 6.5),
        ]
        for g in gestures {
            composer.add(g)
            // Every report repeats up to three earlier samples of each kind.
            try socket.send(phone.seal(.input(composer.report)))
        }
        let expected: [PointerAction] = [
            .move(dx: 3, dy: -1.5), .move(dx: 2.25, dy: 0.5), .move(dx: -4, dy: 1),
            .move(dx: 0.0625, dy: 8),
            .click(.left, count: 1), .click(.left, count: 2),
            .scroll(dx: 0, dy: 6.5),
        ]
        XCTAssertTrue(waitFor { h.injector.actions.count >= expected.count })
        usleep(100_000)
        XCTAssertEqual(h.injector.actions, expected)

        try socket.send(phone.seal(.ping(0xDEAD_BEEF)))
        let pong = try XCTUnwrap(socket.receive(timeout: 1), "no PONG")
        XCTAssertEqual(try phone.open(pong), .pong(0xDEAD_BEEF))
    }

    func testLostPacketIsRecoveredFromHistoryWithoutDoubleCounting() throws {
        let h = try startServer()
        let (socket, phone) = try connectPhone(h)
        var composer = InputComposer()
        composer.add(.move(dx: 1, dy: 0)); try socket.send(phone.seal(.input(composer.report)))
        composer.add(.move(dx: 2, dy: 0)) // this packet is "lost": never sent
        _ = try phone.seal(.input(composer.report))
        composer.add(.move(dx: 3, dy: 0)); try socket.send(phone.seal(.input(composer.report)))
        XCTAssertTrue(waitFor { h.injector.actions.count >= 3 })
        usleep(50_000)
        XCTAssertEqual(h.injector.actions, [.move(dx: 1, dy: 0), .move(dx: 2, dy: 0), .move(dx: 3, dy: 0)])
    }

    func testUnpairedSenderGetsNoReply() throws {
        let h = try startServer()
        let invite = h.server.makeInvite(host: "127.0.0.1")
        let socket = try PlainUDPSocket(host: "127.0.0.1", port: h.port)
        let stranger = try SenderSession(phoneKey: PrivateKey(), macKey: invite.key)
        try socket.send(stranger.hello())
        XCTAssertNil(socket.receive(timeout: 0.3), "HELLO from an unpaired phone must get no reply")

        // A pair request with the wrong token is dropped silently too.
        var forged = invite
        forged.token = Data(repeating: 7, count: 16)
        try socket.send(stranger.pairRequest(invite: forged, phoneName: "Mallory"))
        XCTAssertNil(socket.receive(timeout: 0.3))
        XCTAssertTrue(h.injector.actions.isEmpty)
        XCTAssertTrue(h.server.pairedPhones.isEmpty)
    }

    func testPairingWaitsForApproval() throws {
        let h = try startServer(autoApprove: false)
        let invite = h.server.makeInvite(host: "127.0.0.1")
        let socket = try PlainUDPSocket(host: "127.0.0.1", port: h.port)
        let phone = try SenderSession(phoneKey: PrivateKey(), macKey: invite.key)
        try socket.send(phone.pairRequest(invite: invite, phoneName: "Waiting Phone"))
        XCTAssertNil(socket.receive(timeout: 0.3), "nothing is sent before the person clicks Allow")
        XCTAssertTrue(h.server.pairedPhones.isEmpty)
        XCTAssertTrue(h.store.loadPaired().isEmpty)

        let request = try XCTUnwrap(h.events.events.compactMap { e -> PairingRequest<PeerAddress>? in
            if case .pairingRequested(let r) = e { return r } else { return nil }
        }.first)
        XCTAssertEqual(request.phone.name, "Waiting Phone")
        h.server.approve(request)
        let accept = try XCTUnwrap(socket.receive(timeout: 1))
        XCTAssertTrue(phone.isPairAccepted(accept, invite: invite))
        XCTAssertEqual(h.store.loadPaired().map(\.name), ["Waiting Phone"])
    }

    func testHeldButtonIsReleasedAfterHalfASecondOfSilence() throws {
        let h = try startServer()
        let (socket, phone) = try connectPhone(h)
        var composer = InputComposer()
        composer.buttons = .left
        let sentAt = Date()
        try socket.send(phone.seal(.input(composer.report)))
        XCTAssertTrue(waitFor { h.injector.actions == [.buttonDown(.left)] })

        usleep(400_000)
        XCTAssertEqual(h.injector.actions, [.buttonDown(.left)], "still held 400 ms after the last packet")
        XCTAssertTrue(waitFor(1) { h.injector.actions.count == 2 })
        let releasedAfter = Date().timeIntervalSince(sentAt)
        XCTAssertEqual(h.injector.actions, [.buttonDown(.left), .buttonUp(.left)])
        XCTAssertGreaterThanOrEqual(releasedAfter, 0.5)
        XCTAssertLessThan(releasedAfter, 0.75, "the 100 ms timer should release soon after 500 ms")
    }

    func testRevokeDropsSessionAndIgnoresFurtherPackets() throws {
        let h = try startServer()
        let (socket, phone) = try connectPhone(h)
        var composer = InputComposer()
        composer.buttons = .left
        composer.add(.move(dx: 1, dy: 1))
        try socket.send(phone.seal(.input(composer.report)))
        XCTAssertTrue(waitFor { h.injector.actions.count == 2 })

        let key = phone.phoneKey.publicKey.rawRepresentation
        h.server.revoke(key: key)
        XCTAssertTrue(waitFor { h.server.pairedPhones.isEmpty })
        XCTAssertEqual(h.injector.actions.last, .buttonUp(.left), "revoking releases held buttons")
        XCTAssertTrue(h.server.connectedPhones.isEmpty)
        XCTAssertTrue(h.store.loadPaired().isEmpty, "revocation is persisted")
        XCTAssertTrue(h.events.events.contains { if case .disconnected = $0 { return true } else { return false } })

        let before = h.injector.actions
        composer.add(.move(dx: 5, dy: 5))
        try socket.send(phone.seal(.input(composer.report)))
        try socket.send(phone.seal(.ping(1)))
        XCTAssertNil(socket.receive(timeout: 0.3), "a revoked phone's packets get no reply")
        try socket.send(phone.hello())
        XCTAssertNil(socket.receive(timeout: 0.3), "a revoked phone cannot handshake again")
        XCTAssertEqual(h.injector.actions, before)
    }

    func testPairedPhonesSurviveRestart() throws {
        let h = try startServer()
        let (_, phone) = try connectPhone(h)
        h.server.stop()

        let again = try ReceiverServer(config: ServerConfig(port: 0, serviceName: nil, loopbackOnly: true),
                                       store: h.store, injector: RecordingInjector())
        again.start()
        defer { again.stop() }
        let port = try XCTUnwrap(again.waitUntilListening())
        XCTAssertEqual(again.publicKey, h.server.publicKey, "the Mac key is reloaded, not regenerated")
        let socket = try PlainUDPSocket(host: "127.0.0.1", port: port)
        try socket.send(phone.hello())
        let welcome = try XCTUnwrap(socket.receive(timeout: 1))
        XCTAssertNoThrow(try phone.handleWelcome(welcome))
    }
}
