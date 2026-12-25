import XCTest
@testable import TrackpadCore

/// Replays recorded-style touch traces on a 390 x 844 pt pad.
final class GestureTests: XCTestCase {
    var g = GestureRecognizer(width: 390, height: 844)

    override func setUp() { g = GestureRecognizer(width: 390, height: 844) }

    private func tap(id: Int = 1, x: Double = 200, y: Double = 400, at t: Double, hold: Double = 0.08) -> [Gesture] {
        g.feed([TouchSample(id: id, x: x, y: y, phase: .began, t: t),
                TouchSample(id: id, x: x + 1, y: y, phase: .moved, t: t + hold / 2),
                TouchSample(id: id, x: x + 1, y: y, phase: .ended, t: t + hold)])
    }

    func testOneFingerDragMovesAndDoesNotClick() {
        let out = g.feed([TouchSample(id: 1, x: 100, y: 100, phase: .began, t: 0),
                          TouchSample(id: 1, x: 104, y: 103, phase: .moved, t: 0.008),
                          TouchSample(id: 1, x: 110, y: 103, phase: .moved, t: 0.016),
                          TouchSample(id: 1, x: 110, y: 103, phase: .ended, t: 0.1)])
        XCTAssertEqual(out, [.move(dx: 4, dy: 3), .move(dx: 6, dy: 0)])
    }

    func testTapDoubleTapAndTripleTapClickOnLift() {
        XCTAssertEqual(tap(at: 0).last, .click(.left, count: 1))
        XCTAssertEqual(tap(at: 0.3).last, .click(.left, count: 2))
        XCTAssertEqual(tap(at: 0.6).last, .click(.left, count: 3))
        XCTAssertEqual(tap(at: 0.9).last, .click(.left, count: 1))
    }

    func testSlowSecondTapIsASingleClick() {
        _ = tap(at: 0)
        XCTAssertEqual(tap(at: 1.0).last, .click(.left, count: 1))
    }

    func testFarSecondTapIsASingleClick() {
        _ = tap(at: 0)
        XCTAssertEqual(tap(x: 300, at: 0.2).last, .click(.left, count: 1))
    }

    func testLongPressOrMovedTouchDoesNotClick() {
        XCTAssertFalse(tap(at: 0, hold: 0.3).contains(.click(.left, count: 1)))
        let moved = g.feed([TouchSample(id: 1, x: 100, y: 100, phase: .began, t: 5),
                            TouchSample(id: 1, x: 109, y: 100, phase: .moved, t: 5.05),
                            TouchSample(id: 1, x: 109, y: 100, phase: .ended, t: 5.1)])
        XCTAssertEqual(moved, [.move(dx: 9, dy: 0)])
    }

    func testTwoFingerTapRightClicks() {
        let out = g.feed([TouchSample(id: 1, x: 150, y: 400, phase: .began, t: 0),
                          TouchSample(id: 2, x: 210, y: 400, phase: .began, t: 0.02),
                          TouchSample(id: 1, x: 150, y: 400, phase: .ended, t: 0.1),
                          TouchSample(id: 2, x: 210, y: 400, phase: .ended, t: 0.12)])
        XCTAssertEqual(out, [.click(.right, count: 1)])
    }

    func testTwoFingerDragScrollsByTheCentroidAndNeverMoves() {
        let out = g.feed([TouchSample(id: 1, x: 150, y: 400, phase: .began, t: 0),
                          TouchSample(id: 2, x: 210, y: 400, phase: .began, t: 0.01),
                          TouchSample(id: 1, x: 150, y: 410, phase: .moved, t: 0.02),
                          TouchSample(id: 2, x: 210, y: 410, phase: .moved, t: 0.02),
                          TouchSample(id: 1, x: 150, y: 430, phase: .moved, t: 0.03),
                          TouchSample(id: 2, x: 210, y: 430, phase: .moved, t: 0.03),
                          TouchSample(id: 1, x: 150, y: 430, phase: .ended, t: 0.2),
                          TouchSample(id: 2, x: 220, y: 440, phase: .moved, t: 0.21),
                          TouchSample(id: 2, x: 220, y: 440, phase: .ended, t: 0.22)])
        XCTAssertEqual(out, [.scroll(dx: 0, dy: 5), .scroll(dx: 0, dy: 5), .scroll(dx: 0, dy: 10), .scroll(dx: 0, dy: 10)])
    }

    func testTouchesStartingInTheEdgeMarginAreIgnored() {
        let out = g.feed([TouchSample(id: 1, x: 10, y: 400, phase: .began, t: 0),
                          TouchSample(id: 1, x: 60, y: 400, phase: .moved, t: 0.02),
                          TouchSample(id: 1, x: 60, y: 400, phase: .ended, t: 0.05)])
        XCTAssertEqual(out, [])
        XCTAssertEqual(tap(x: 200, y: 830, at: 1), [])
        XCTAssertEqual(tap(x: 21, y: 21, at: 2).last, .click(.left, count: 1))
    }

    func testThreeFingersDoNothing() {
        let out = g.feed([TouchSample(id: 1, x: 100, y: 400, phase: .began, t: 0),
                          TouchSample(id: 2, x: 150, y: 400, phase: .began, t: 0.01),
                          TouchSample(id: 3, x: 200, y: 400, phase: .began, t: 0.02),
                          TouchSample(id: 1, x: 100, y: 420, phase: .moved, t: 0.03),
                          TouchSample(id: 1, x: 100, y: 420, phase: .ended, t: 0.05),
                          TouchSample(id: 2, x: 150, y: 400, phase: .ended, t: 0.05),
                          TouchSample(id: 3, x: 200, y: 400, phase: .ended, t: 0.05)])
        XCTAssertEqual(out, [])
    }

    func testCancelledTouchDoesNotClick() {
        let out = g.feed([TouchSample(id: 1, x: 200, y: 400, phase: .began, t: 0),
                          TouchSample(id: 1, x: 200, y: 400, phase: .cancelled, t: 0.05)])
        XCTAssertEqual(out, [])
    }

    func testComposerKeepsTheLastThreeOfEachKind() {
        var c = InputComposer()
        for i in 1...5 { c.add(.move(dx: Double(i), dy: 0)) }
        c.add(.click(.left, count: 1))
        XCTAssertEqual(c.report.moves.map(\.pointsX), [3, 4, 5])
        XCTAssertEqual(c.report.clicks.map(\.id), [6])
        c.reset()
        XCTAssertEqual(c.report, InputReport())
    }
}
