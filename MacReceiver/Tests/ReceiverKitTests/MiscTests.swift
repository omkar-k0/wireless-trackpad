import CoreImage
import Foundation
import ReceiverKit
import TrackpadCore
import XCTest

final class MiscTests: XCTestCase {
    func testQRCodeDecodesBackToTheInviteURL() throws {
        let invite = PairingInvite(name: "Mac", host: "192.168.1.10", port: 47832,
                                   key: Data(repeating: 5, count: 32), token: Data(repeating: 6, count: 16))
        let cg = try XCTUnwrap(QRCode.image(for: invite.url, moduleSize: 8))
        XCTAssertEqual(cg.width % 8, 0, "whole pixels per module keeps it crisp")
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil))
        let found = detector.features(in: CIImage(cgImage: cg)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(found, [invite.url])
        XCTAssertEqual(PairingInvite.parse(found[0]), invite)
    }

    func testOptionsParse() throws {
        let o = try ReceiverOptions.parse(["--port", "5000", "--dry-run", "--auto-approve", "--print-invite",
                                           "--invite-host", "10.0.0.2", "--snapshot", "/tmp/x.png", "--headless", "--data-dir", "/tmp/d"])
        XCTAssertEqual(o.port, 5000)
        XCTAssertTrue(o.dryRun && o.autoApprove && o.printInvite && o.headless)
        XCTAssertEqual(o.inviteHost, "10.0.0.2")
        XCTAssertEqual(o.snapshot, "/tmp/x.png")
        XCTAssertEqual(o.dataDir, "/tmp/d")
        XCTAssertEqual(try ReceiverOptions.parse([]), ReceiverOptions())
        XCTAssertThrowsError(try ReceiverOptions.parse(["--port", "99999"]))
        XCTAssertThrowsError(try ReceiverOptions.parse(["--bogus"]))
        XCTAssertThrowsError(try ReceiverOptions.parse(["--port"]))
        XCTAssertTrue(try ReceiverOptions.parse(["--log-actions"]).logActions)
        XCTAssertTrue(try ReceiverOptions.parse(["--show-pairing"]).showPairing)
        XCTAssertEqual(try ReceiverOptions.parse(["--name", "Studio Mac"]).name, "Studio Mac")
        XCTAssertEqual(try ReceiverOptions.parse(["--snapshot-window", "/tmp/w.png"]).snapshotWindow, "/tmp/w.png")
    }

    func testLoggingInjectorLogsThenForwards() {
        let inner = RecordingInjector()
        var lines: [String] = []
        let logger = LoggingInjector(inner) { lines.append($0) }
        logger.perform(.click(.right, count: 1))
        XCTAssertEqual(lines, ["ACTION click right count=1"])
        XCTAssertEqual(inner.actions, [.click(.right, count: 1)])
    }

    func testPrimaryIPv4IsNotLoopback() {
        if let ip = NetworkInfo.primaryIPv4() {
            XCTAssertFalse(ip.hasPrefix("127."))
            XCTAssertEqual(ip.split(separator: ".").count, 4)
        }
    }
}
