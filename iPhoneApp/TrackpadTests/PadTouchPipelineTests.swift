import TrackpadCore
import XCTest
@testable import Trackpad

/// Recorded touch traces replayed through the pad's touch pipeline exactly as
/// PadView feeds it: one call per UIKit callback, coalesced samples in order.
final class PadTouchPipelineTests: XCTestCase {
    private var pipeline = PadTouchPipeline(size: CGSize(width: 390, height: 844))

    private func p(_ x: Double, _ y: Double, _ t: Double) -> TouchTrack.Point { .init(x: x, y: y, t: t) }

    private func tap(finger: Int, at x: Double, _ y: Double, t: Double) -> [Gesture] {
        pipeline.handle(.began, [TouchTrack(finger: finger, points: [p(x, y, t)])])
            + pipeline.handle(.moved, [TouchTrack(finger: finger, points: [p(x + 1, y, t + 0.03), p(x + 2, y + 1, t + 0.05)])])
            + pipeline.handle(.ended, [TouchTrack(finger: finger, points: [p(x + 2, y + 1, t + 0.09)])])
    }

    private func sums(_ gs: [Gesture]) -> (move: (Double, Double), scroll: (Double, Double)) {
        var m = (0.0, 0.0), s = (0.0, 0.0)
        for g in gs {
            switch g {
            case let .move(dx, dy): m.0 += dx; m.1 += dy
            case let .scroll(dx, dy): s.0 += dx; s.1 += dy
            case .click: break
            }
        }
        return (m, s)
    }

    func testTapClicksOnceOnLift() {
        let began = pipeline.handle(.began, [TouchTrack(finger: 1, points: [p(200, 400, 1)])])
        XCTAssertEqual(began, [])
        let lifted = pipeline.handle(.ended, [TouchTrack(finger: 1, points: [p(201, 400, 1.08)])])
        XCTAssertEqual(lifted.last, .click(.left, count: 1))
    }

    func testDoubleTapSendsClickCountTwo() {
        let first = tap(finger: 1, at: 200, 400, t: 1)
        let second = tap(finger: 2, at: 204, 402, t: 1.25)
        XCTAssertEqual(first.filter(isClick), [.click(.left, count: 1)])
        XCTAssertEqual(second.filter(isClick), [.click(.left, count: 2)])
    }

    func testTripleTapSendsClickCountThree() {
        let clicks = [tap(finger: 1, at: 200, 400, t: 1), tap(finger: 2, at: 200, 400, t: 1.25), tap(finger: 3, at: 200, 400, t: 1.5)]
            .flatMap { $0.filter(isClick) }
        XCTAssertEqual(clicks, [.click(.left, count: 1), .click(.left, count: 2), .click(.left, count: 3)])
    }

    func testTwoFingerTapRightClicks() {
        var out = pipeline.handle(.began, [TouchTrack(finger: "a", points: [p(150, 400, 1)])])
        out += pipeline.handle(.began, [TouchTrack(finger: "b", points: [p(240, 410, 1.02)])])
        out += pipeline.handle(.ended, [TouchTrack(finger: "a", points: [p(150, 400, 1.1)]),
                                        TouchTrack(finger: "b", points: [p(240, 410, 1.1)])])
        XCTAssertEqual(out, [.click(.right, count: 1)])
    }

    func testTwoFingerDragScrollsByTheFingersTravel() {
        var out = pipeline.handle(.began, [TouchTrack(finger: "a", points: [p(150, 500, 1)]),
                                           TouchTrack(finger: "b", points: [p(240, 500, 1)])])
        var y = 500.0, t = 1.0
        for _ in 0..<3 {
            var a: [TouchTrack.Point] = [], b: [TouchTrack.Point] = []
            for _ in 0..<3 { y -= 10; t += 0.008; a.append(p(150, y, t)); b.append(p(240, y, t)) }
            out += pipeline.handle(.moved, [TouchTrack(finger: "a", points: a), TouchTrack(finger: "b", points: b)])
        }
        out += pipeline.handle(.ended, [TouchTrack(finger: "a", points: [p(150, y, t + 0.01)]),
                                        TouchTrack(finger: "b", points: [p(240, y, t + 0.01)])])

        XCTAssertFalse(out.isEmpty)
        XCTAssertTrue(out.allSatisfy { if case .scroll = $0 { return true } else { return false } }, "\(out)")
        let s = sums(out).scroll
        XCTAssertEqual(s.0, 0, accuracy: 1e-9)
        XCTAssertEqual(s.1, -90, accuracy: 1e-9)
    }

    func testCoalescedSamplesInEndedCallbackStillMove() {
        var out = pipeline.handle(.began, [TouchTrack(finger: 1, points: [p(100, 300, 1)])])
        out += pipeline.handle(.moved, [TouchTrack(finger: 1, points: [p(105, 300, 1.01), p(110, 300, 1.02), p(115, 300, 1.03)])])
        // The lift callback can carry the last few positions too; only its final sample lifts.
        out += pipeline.handle(.ended, [TouchTrack(finger: 1, points: [p(120, 302, 1.04), p(125, 304, 1.05)])])
        let m = sums(out).move
        XCTAssertEqual(m.0, 25, accuracy: 1e-9)
        XCTAssertEqual(m.1, 4, accuracy: 1e-9)
        XCTAssertFalse(out.contains(where: isClick), "a drag is not a tap")
    }

    func testTouchesStartingInTheEdgeMarginDoNothing() {
        var out = pipeline.handle(.began, [TouchTrack(finger: 1, points: [p(12, 400, 1)])])
        out += pipeline.handle(.moved, [TouchTrack(finger: 1, points: [p(60, 400, 1.02), p(120, 400, 1.04)])])
        out += pipeline.handle(.ended, [TouchTrack(finger: 1, points: [p(120, 400, 1.06)])])
        out += pipeline.handle(.began, [TouchTrack(finger: 2, points: [p(200, 834, 2)])])
        out += pipeline.handle(.ended, [TouchTrack(finger: 2, points: [p(200, 834, 2.05)])])
        XCTAssertEqual(out, [])
    }

    private func isClick(_ g: Gesture) -> Bool { if case .click = g { return true } else { return false } }
}
