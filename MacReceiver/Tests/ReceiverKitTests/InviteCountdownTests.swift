import Foundation
import ReceiverKit
import TrackpadCore
import XCTest

/// Intent: the pairing window shows how long the one-time code (120 s) has left,
/// warns shortly before it dies and shows an expired state afterwards.
final class InviteCountdownTests: XCTestCase {
    private let created = Date(timeIntervalSince1970: 1_000_000)
    private func countdown(after seconds: TimeInterval) -> InviteCountdown {
        InviteCountdown(created: created, now: created.addingTimeInterval(seconds), lifetime: PairingInvite.tokenLifetime)
    }

    func testFreshCodeShowsTwoMinutesAndFullBar() {
        let c = countdown(after: 0)
        XCTAssertEqual(c.text, "2:00")
        XCTAssertEqual(c.fraction, 1)
        XCTAssertFalse(c.isWarning)
        XCTAssertFalse(c.isExpired)
    }

    func testTextCountsDownInMinutesAndSeconds() {
        XCTAssertEqual(countdown(after: 41).text, "1:19")
        XCTAssertEqual(countdown(after: 60).text, "1:00")
        XCTAssertEqual(countdown(after: 114.2).text, "0:06", "rounds up so 0:00 only shows when it is gone")
        XCTAssertEqual(countdown(after: 60).fraction, 0.5, accuracy: 1e-9)
    }

    func testWarnsInTheLastTwentySecondsOnly() {
        XCTAssertFalse(countdown(after: 100).isWarning, "exactly 20 s left is not yet a warning")
        XCTAssertTrue(countdown(after: 100.5).isWarning)
        XCTAssertTrue(countdown(after: 119).isWarning)
    }

    func testExpiredAtLifetimeAndBeyond() {
        for after in [120.0, 500] {
            let c = countdown(after: after)
            XCTAssertTrue(c.isExpired)
            XCTAssertFalse(c.isWarning)
            XCTAssertEqual(c.text, "0:00")
            XCTAssertEqual(c.fraction, 0)
        }
    }

    func testNoCodeReadsAsExpiredAndClockSkewCannotExceedLifetime() {
        XCTAssertTrue(InviteCountdown(created: nil, now: created, lifetime: 120).isExpired)
        let skewed = InviteCountdown(created: created, now: created.addingTimeInterval(-30), lifetime: 120)
        XCTAssertEqual(skewed.remaining, 120)
    }
}
