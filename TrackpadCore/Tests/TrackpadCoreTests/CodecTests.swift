import XCTest
@testable import TrackpadCore

final class CodecTests: XCTestCase {
    func testEveryFrameKindRoundTrips() throws {
        let frames: [Frame] = [
            .input(InputReport(buttons: [.left],
                               moves: [DeltaSample(id: 7, dx: -32, dy: 5), DeltaSample(id: 8, dx: 0, dy: Int16.max)],
                               scrolls: [DeltaSample(id: 9, dx: 1, dy: -1)],
                               clicks: [ClickEvent(id: 10, button: .right, count: 1), ClickEvent(id: 11, button: .left, count: 3)])),
            .input(InputReport()),
            .ping(123_456_789_000),
            .pong(UInt64.max),
            .close,
        ]
        for f in frames { XCTAssertEqual(try Frame.decode(f.encode()), f) }
    }

    func testOnlyTheLastThreeSamplesAreSent() throws {
        let moves = (1...5).map { DeltaSample(id: UInt32($0), dx: Int16($0), dy: 0) }
        guard case .input(let r) = try Frame.decode(Frame.input(InputReport(moves: moves)).encode()) else { return XCTFail() }
        XCTAssertEqual(r.moves.map(\.id), [3, 4, 5])
    }

    func testMalformedFramesAreRejected() {
        XCTAssertThrowsError(try Frame.decode([UInt8]()))
        XCTAssertThrowsError(try Frame.decode([0x63]))
        XCTAssertThrowsError(try Frame.decode(Array(Frame.ping(1).encode().dropLast())))
        XCTAssertThrowsError(try Frame.decode(Frame.close.encode() + [0]))
        // A move count above the history depth.
        XCTAssertThrowsError(try Frame.decode([1, 0, 4] + [UInt8](repeating: 0, count: 32) + [0, 0]))
    }

    func testPointsUseSixteenthsAndSaturate() {
        let s = DeltaSample(id: 1, points: 1.5, -0.25)
        XCTAssertEqual(s.dx, 24); XCTAssertEqual(s.dy, -4)
        XCTAssertEqual(s.pointsX, 1.5); XCTAssertEqual(s.pointsY, -0.25)
        XCTAssertEqual(DeltaSample(id: 1, points: 10_000, -10_000).dx, Int16.max)
        XCTAssertEqual(DeltaSample(id: 1, points: 10_000, -10_000).dy, Int16.min)
    }

    func testDataPacketLayoutAndTamperDetection() throws {
        let key = SymmetricKeyFixture.key
        let packet = DataPacket.seal(.ping(42), sessionId: 0xAABBCCDD, counter: 5, key: key)
        // type 1 + session 4 + counter 8 + ciphertext (9) + tag 16
        XCTAssertEqual(packet.count, 13 + 9 + 16)
        XCTAssertEqual(packet[0], PacketType.data.rawValue)
        XCTAssertEqual(Array(packet[1..<5]), [0xDD, 0xCC, 0xBB, 0xAA])
        XCTAssertEqual(try DataPacket.open(packet, key: key), .ping(42))

        for i in [0 + 6, 13, packet.count - 1] {
            var bad = packet; bad[i] ^= 0x01
            XCTAssertThrowsError(try DataPacket.open(bad, key: key), "byte \(i)")
        }
        XCTAssertThrowsError(try DataPacket.open(packet, key: SymmetricKeyFixture.other))
    }

    func testInviteRoundTripsThroughItsURLAndRejectsJunk() {
        let invite = PairingInvite(name: "Studio Mac", host: "192.168.1.20", port: 47832,
                                   key: Data(repeating: 7, count: 32), token: Data(repeating: 9, count: 16))
        XCTAssertTrue(invite.url.hasPrefix("wtrackpad://pair?d="))
        XCTAssertEqual(PairingInvite.parse(invite.url), invite)
        XCTAssertNil(PairingInvite.parse("https://example.com"))
        XCTAssertNil(PairingInvite.parse("wtrackpad://pair?d=bm90IGpzb24"))
        var short = invite; short.key = Data(repeating: 1, count: 31)
        XCTAssertNil(PairingInvite.parse(short.url))
    }
}

import CryptoKit
enum SymmetricKeyFixture {
    static let key = SymmetricKey(data: [UInt8](repeating: 0x11, count: 32))
    static let other = SymmetricKey(data: [UInt8](repeating: 0x22, count: 32))
}
