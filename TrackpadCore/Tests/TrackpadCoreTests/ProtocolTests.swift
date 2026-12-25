import CryptoKit
import XCTest
@testable import TrackpadCore

/// Drives the phone and Mac halves of the protocol against each other with no sockets.
final class ProtocolTests: XCTestCase {
    typealias Engine = ReceiverEngine<String>

    static func key(_ byte: UInt8) -> PrivateKey { try! PrivateKey(rawRepresentation: [UInt8](repeating: byte, count: 32)) }

    var mac: Engine!
    var phone: SenderSession!
    var invite: PairingInvite!

    override func setUp() {
        mac = Engine(staticKey: Self.key(1), paired: [], randomSessionId: { 0x0102_0304 }, makeEphemeral: { Self.key(3) })
        invite = mac.makeInvite(name: "Mac", host: "10.0.0.2", port: 47832, now: 0, token: [UInt8](repeating: 5, count: 16))
        phone = try! SenderSession(phoneKey: Self.key(2), macKey: invite.key)
    }

    private func sends(_ out: [Engine.Output]) -> [[UInt8]] {
        out.compactMap { if case .send(let b, _) = $0 { return b } else { return nil } }
    }

    private func pointer(_ out: [Engine.Output]) -> [PointerAction] {
        out.compactMap { if case .pointer(let a) = $0 { return a } else { return nil } }
    }

    private func pair(at now: TimeInterval = 1) throws {
        let out = mac.handle(phone.pairRequest(invite: invite, phoneName: "iPhone"), from: "phone", now: now)
        guard case .pairingRequested(let req)? = out.first else { return XCTFail("no pairing request: \(out)") }
        XCTAssertEqual(req.phone.name, "iPhone")
        let reply = sends(mac.approve(req))
        XCTAssertEqual(reply.count, 1)
        XCTAssertTrue(phone.isPairAccepted(reply[0], invite: invite))
    }

    private func connect(at now: TimeInterval = 2) throws {
        let out = mac.handle(try phone.hello(ephemeral: Self.key(4)), from: "phone", now: now)
        let reply = sends(out)
        XCTAssertEqual(reply.count, 1)
        try phone.handleWelcome(reply[0])
        XCTAssertTrue(out.contains(.connected(PairedPhone(key: Self.key(2).publicKey.rawRepresentation, name: "iPhone"))))
    }

    func testHandshakeDerivesFixedKeys() throws {
        // Fixed private keys 0x01.., 0x02.., 0x03.., 0x04.. (Mac static, phone static,
        // Mac ephemeral, phone ephemeral). Changing the derivation breaks this on purpose:
        // a phone and Mac on different versions would no longer talk.
        let macS = Self.key(1), phoneS = Self.key(2), macE = Self.key(3), phoneE = Self.key(4)
        let mk = Handshake.deriveKeys(ee: try macE.sharedSecretFromKeyAgreement(with: phoneE.publicKey),
                                      es: try macS.sharedSecretFromKeyAgreement(with: phoneE.publicKey),
                                      se: try macE.sharedSecretFromKeyAgreement(with: phoneS.publicKey),
                                      phoneEphemeral: phoneE.publicKey, macEphemeral: macE.publicKey)
        let pk = Handshake.deriveKeys(ee: try phoneE.sharedSecretFromKeyAgreement(with: macE.publicKey),
                                      es: try phoneE.sharedSecretFromKeyAgreement(with: macS.publicKey),
                                      se: try phoneS.sharedSecretFromKeyAgreement(with: macE.publicKey),
                                      phoneEphemeral: phoneE.publicKey, macEphemeral: macE.publicKey)
        let hex = { (k: SymmetricKey) in k.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() } }
        XCTAssertEqual(hex(mk.phoneToMac), hex(pk.phoneToMac))
        XCTAssertEqual(hex(mk.macToPhone), hex(pk.macToPhone))
        XCTAssertNotEqual(hex(mk.phoneToMac), hex(mk.macToPhone))
        XCTAssertEqual(hex(mk.phoneToMac), Vectors.phoneToMac)
        XCTAssertEqual(hex(mk.macToPhone), Vectors.macToPhone)
        XCTAssertEqual(hex(mk.confirm), Vectors.confirm)
    }

    func testPairConnectAndDriveThePointer() throws {
        try pair()
        try connect()
        XCTAssertEqual(phone.sessionId, 0x0102_0304)

        var c = InputComposer()
        c.add(.move(dx: 2, dy: -1))
        var out = mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 3)
        XCTAssertEqual(pointer(out), [.move(dx: 2, dy: -1)])

        c.add(.move(dx: 0.5, dy: 0))
        c.add(.click(.left, count: 2))
        c.add(.scroll(dx: 0, dy: 3))
        out = mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 3.01)
        XCTAssertEqual(pointer(out), [.move(dx: 0.5, dy: 0), .scroll(dx: 0, dy: 3), .click(.left, count: 2)])

        let pong = sends(mac.handle(try phone.seal(.ping(77)), from: "phone", now: 3.02))
        XCTAssertEqual(try phone.open(pong[0]), .pong(77))
    }

    func testLostPacketIsRecoveredFromHistoryWithoutDoubleCounting() throws {
        try pair(); try connect()
        var c = InputComposer()
        c.add(.move(dx: 1, dy: 0))
        _ = mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 3)
        c.add(.move(dx: 2, dy: 0))
        _ = try phone.seal(.input(c.report)) // lost on the way
        c.add(.move(dx: 3, dy: 0))
        let out = mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 3.02)
        XCTAssertEqual(pointer(out), [.move(dx: 2, dy: 0), .move(dx: 3, dy: 0)])
    }

    func testReplayedAndTamperedPacketsAreDropped() throws {
        try pair(); try connect()
        var c = InputComposer(); c.add(.click(.left, count: 1))
        let packet = try phone.seal(.input(c.report))
        XCTAssertEqual(pointer(mac.handle(packet, from: "phone", now: 3)).count, 1)
        XCTAssertTrue(mac.handle(packet, from: "phone", now: 3.1).isEmpty)

        c.add(.click(.left, count: 1))
        var bad = try phone.seal(.input(c.report)); bad[bad.count - 20] ^= 0xFF
        XCTAssertTrue(mac.handle(bad, from: "attacker", now: 3.2).isEmpty)
    }

    func testUnpairedPhoneGetsNoReply() throws {
        let stranger = try SenderSession(phoneKey: Self.key(9), macKey: invite.key)
        XCTAssertTrue(mac.handle(try stranger.hello(), from: "x", now: 1).isEmpty)
        XCTAssertTrue(mac.handle([0x10] + [UInt8](repeating: 0, count: 40), from: "x", now: 1).isEmpty)
        XCTAssertTrue(mac.handle([], from: "x", now: 1).isEmpty)
    }

    func testPairingTokenIsOneTimeAndExpiresAfter120Seconds() throws {
        let late = mac.handle(phone.pairRequest(invite: invite, phoneName: "iPhone"), from: "p", now: 121)
        XCTAssertTrue(late.isEmpty)

        invite = mac.makeInvite(name: "Mac", host: "h", port: 1, now: 200)
        var wrong = invite!; wrong.token = Data(repeating: 0, count: 16)
        XCTAssertTrue(mac.handle(phone.pairRequest(invite: wrong, phoneName: "iPhone"), from: "p", now: 201).isEmpty)
        XCTAssertEqual(mac.handle(phone.pairRequest(invite: invite, phoneName: "iPhone"), from: "p", now: 202).count, 1)
        let other = try SenderSession(phoneKey: Self.key(8), macKey: invite.key)
        XCTAssertTrue(mac.handle(other.pairRequest(invite: invite, phoneName: "Other"), from: "q", now: 203).isEmpty)
    }

    func testDeniedPhoneCannotConnect() throws {
        let out = mac.handle(phone.pairRequest(invite: invite, phoneName: "iPhone"), from: "phone", now: 1)
        guard case .pairingRequested(let req)? = out.first else { return XCTFail() }
        mac.deny(req)
        XCTAssertTrue(mac.approve(req).isEmpty)
        XCTAssertTrue(mac.handle(try phone.hello(), from: "phone", now: 2).isEmpty)
    }

    func testWelcomeFromAnImpostorIsRejected() throws {
        try pair()
        _ = try phone.hello(ephemeral: Self.key(4))
        // An impostor without the Mac's static key cannot produce a valid confirm.
        let fake = Welcome(sessionId: 1, macEphemeral: Array(Self.key(6).publicKey.rawRepresentation), confirm: [UInt8](repeating: 0, count: 32))
        XCTAssertThrowsError(try phone.handleWelcome(fake.encode()))
        XCTAssertFalse(phone.isEstablished)
    }

    func testHeldButtonIsReleasedAfter500msOfSilence() throws {
        try pair(); try connect()
        var c = InputComposer(); c.buttons = [.left]
        XCTAssertEqual(pointer(mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 10)), [.buttonDown(.left)])
        XCTAssertTrue(mac.tick(now: 10.49).isEmpty)
        XCTAssertEqual(pointer(mac.tick(now: 10.5)), [.buttonUp(.left)])
        XCTAssertTrue(mac.tick(now: 11).isEmpty)
    }

    func testReconnectReplacesTheOldSessionAndReleasesButtons() throws {
        try pair(); try connect()
        var c = InputComposer(); c.buttons = [.left]
        _ = mac.handle(try phone.seal(.input(c.report)), from: "phone", now: 3)
        let oldPacket = try phone.seal(.ping(1))
        let out = mac.handle(try phone.hello(ephemeral: Self.key(7)), from: "phone-new-ip", now: 4)
        XCTAssertEqual(pointer(out), [.buttonUp(.left)])
        try phone.handleWelcome(sends(out)[0])
        XCTAssertEqual(mac.connectedPhones.count, 1)
        XCTAssertTrue(sends(mac.handle(oldPacket, from: "phone", now: 4.1)).isEmpty)
    }

    func testRevokeEndsTheSessionAndBlocksReconnect() throws {
        try pair(); try connect()
        let out = mac.revoke(key: Self.key(2).publicKey.rawRepresentation)
        XCTAssertEqual(out.count, 1)
        XCTAssertTrue(mac.handle(try phone.seal(.ping(1)), from: "phone", now: 5).isEmpty)
        XCTAssertTrue(mac.handle(try phone.hello(), from: "phone", now: 5).isEmpty)
    }

    func testCloseFrameEndsTheSession() throws {
        try pair(); try connect()
        let out = mac.handle(try phone.seal(.close), from: "phone", now: 3)
        XCTAssertEqual(out.count, 1)
        XCTAssertTrue(mac.connectedPhones.isEmpty)
    }
}

/// Computed separately by a pure-Python X25519 (RFC 7748) and HKDF-SHA256
/// (RFC 5869) implementation, not by CryptoKit.
enum Vectors {
    static let phoneToMac = "da68ab7f2b7bde239c0c6dc1b8f89dfb88c4a54a5bec48cc4788ed8719396ad8"
    static let macToPhone = "60ce31168b00f6dc979db25ea1018b0fb7ce865638a203aea6d2fe8cc2dda190"
    static let confirm = "f6e513498196567514762f114aa95b143591d48fd9ef887f5a32b576dd740705"
}
