import XCTest
@testable import TrackpadCore

final class TuningTests: XCTestCase {
    func testHigherSensitivityMovesFurther() {
        let low = PointerCurve(sensitivity: 1, acceleration: 0).apply(dx: 3, dy: 4)
        let high = PointerCurve(sensitivity: 3, acceleration: 0).apply(dx: 3, dy: 4)
        XCTAssertEqual(low.dx, 3, accuracy: 1e-9); XCTAssertEqual(high.dx, 9, accuracy: 1e-9)
    }

    func testAccelerationAddsGainOnlyForFastStrokes() {
        let c = PointerCurve(sensitivity: 1, acceleration: 1)
        let slowGain = c.apply(dx: 0.5, dy: 0).dx / 0.5
        let fastGain = c.apply(dx: 24, dy: 0).dx / 24
        XCTAssertLessThan(slowGain, 1.05)
        XCTAssertEqual(fastGain, 2, accuracy: 1e-9)
    }

    func testSettingsAreClampedToTheirRanges() {
        let c = PointerCurve(sensitivity: 100, acceleration: -1, scrollSpeed: 0)
        XCTAssertEqual(c.sensitivity, PointerCurve.sensitivityRange.upperBound)
        XCTAssertEqual(c.acceleration, 0)
        XCTAssertEqual(c.scrollSpeed, PointerCurve.scrollRange.lowerBound)
    }

    func testNaturalScrollFollowsTheFinger() {
        let c = PointerCurve(scrollSpeed: 2)
        XCTAssertEqual(c.wheel(fingerDx: 0, fingerDy: 5, natural: true).vertical, 10)
        XCTAssertEqual(c.wheel(fingerDx: 0, fingerDy: 5, natural: false).vertical, -10)
        XCTAssertEqual(c.wheel(fingerDx: -3, fingerDy: 0, natural: true).horizontal, -6)
    }

    func testReconnectTriesEverySecondForFiveSecondsThenGivesUp() {
        var p = ReconnectPolicy(startedAt: 100)
        XCTAssertEqual(p.step(now: 100, bonjourResolved: true), .attempt([.bonjour, .qrAddress]))
        XCTAssertEqual(p.step(now: 100.4, bonjourResolved: true), .wait(until: 101))
        XCTAssertEqual(p.step(now: 101, bonjourResolved: false), .attempt([.qrAddress]))
        XCTAssertEqual(p.step(now: 103.5, bonjourResolved: true), .attempt([.bonjour, .qrAddress]))
        XCTAssertEqual(p.step(now: 103.9, bonjourResolved: true), .wait(until: 104))
        XCTAssertEqual(p.step(now: 105, bonjourResolved: true), .attempt([.bonjour, .qrAddress]))
        XCTAssertEqual(p.step(now: 105.01, bonjourResolved: true), .giveUp)
    }

    func testLatencyPercentiles() {
        let s = LatencyStats((1...100).map(Double.init))!
        XCTAssertEqual(s.p50, 50); XCTAssertEqual(s.p95, 95); XCTAssertEqual(s.p99, 99); XCTAssertEqual(s.count, 100)
        XCTAssertNil(LatencyStats([]))
        XCTAssertEqual(LatencyStats([7])?.p99, 7)
    }

    func testSequenceComparisonWraps() {
        XCTAssertTrue(isNewer(1, than: UInt32.max))
        XCTAssertFalse(isNewer(UInt32.max, than: 1))
        XCTAssertFalse(isNewer(5, than: 5))
    }
}
