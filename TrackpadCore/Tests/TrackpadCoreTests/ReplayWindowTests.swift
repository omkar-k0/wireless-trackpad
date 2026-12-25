import XCTest
@testable import TrackpadCore

final class ReplayWindowTests: XCTestCase {
    private func take(_ w: inout ReplayWindow, _ c: UInt64) -> Bool {
        guard w.accepts(c) else { return false }
        w.commit(c); return true
    }

    func testAcceptsInOrderAndRejectsRepeats() {
        var w = ReplayWindow()
        XCTAssertFalse(take(&w, 0))
        for c in 1...10 { XCTAssertTrue(take(&w, UInt64(c))) }
        XCTAssertFalse(take(&w, 10))
        XCTAssertFalse(take(&w, 3))
    }

    func testAcceptsReorderedPacketsInsideTheWindowOnce() {
        var w = ReplayWindow()
        XCTAssertTrue(take(&w, 100))
        XCTAssertTrue(take(&w, 99))
        XCTAssertTrue(take(&w, 37))   // 63 behind: last slot
        XCTAssertFalse(take(&w, 36))  // 64 behind: outside
        XCTAssertFalse(take(&w, 99))
        XCTAssertTrue(take(&w, 98))
    }

    func testBigJumpClearsHistory() {
        var w = ReplayWindow()
        XCTAssertTrue(take(&w, 5))
        XCTAssertTrue(take(&w, 1_000))
        XCTAssertFalse(take(&w, 5))
        XCTAssertTrue(take(&w, 999))
    }

    func testCheckingDoesNotMoveTheWindow() {
        var w = ReplayWindow()
        XCTAssertTrue(take(&w, 10))
        XCTAssertTrue(w.accepts(10_000))
        XCTAssertTrue(take(&w, 9))
    }
}
