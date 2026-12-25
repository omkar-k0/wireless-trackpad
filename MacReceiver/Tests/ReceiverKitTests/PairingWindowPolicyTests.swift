import ReceiverKit
import XCTest

final class PairingWindowPolicyTests: XCTestCase {
    func testAppBundleOpensToThePairingWindow() throws {
        XCTAssertTrue(PairingWindowPolicy.opensAtLaunch(try .parse([]), launchedAsAppBundle: true))
        XCTAssertTrue(PairingWindowPolicy.opensAtLaunch(try .parse(["--log-actions"]), launchedAsAppBundle: true))
        XCTAssertTrue(PairingWindowPolicy.opensAtLaunch(try .parse(["--dry-run"]), launchedAsAppBundle: true))
    }

    func testBareBinaryOpensItOnlyWhenAsked() throws {
        XCTAssertFalse(PairingWindowPolicy.opensAtLaunch(try .parse([]), launchedAsAppBundle: false))
        XCTAssertFalse(PairingWindowPolicy.opensAtLaunch(try .parse(["--dry-run", "--auto-approve"]), launchedAsAppBundle: false))
        XCTAssertTrue(PairingWindowPolicy.opensAtLaunch(try .parse(["--show-pairing"]), launchedAsAppBundle: false))
    }

    func testPrintedInviteKeepsTheWindowShutUnlessAsked() throws {
        let printing = try ReceiverOptions.parse(["--dry-run", "--auto-approve", "--print-invite"])
        XCTAssertFalse(PairingWindowPolicy.opensAtLaunch(printing, launchedAsAppBundle: true))
        XCTAssertFalse(PairingWindowPolicy.opensAtLaunch(printing, launchedAsAppBundle: false))
        XCTAssertTrue(PairingWindowPolicy.opensAtLaunch(try .parse(["--print-invite", "--show-pairing"]), launchedAsAppBundle: false))
    }

    func testHeadlessNeverOpensIt() throws {
        let headless = try ReceiverOptions.parse(["--headless", "--show-pairing"])
        XCTAssertFalse(PairingWindowPolicy.opensAtLaunch(headless, launchedAsAppBundle: true))
        XCTAssertFalse(PairingWindowPolicy.opensOnReopen(headless))
    }

    func testOpeningTheRunningAppAgainShowsIt() throws {
        XCTAssertTrue(PairingWindowPolicy.opensOnReopen(try .parse([])))
        XCTAssertTrue(PairingWindowPolicy.opensOnReopen(try .parse(["--print-invite"])))
    }
}
