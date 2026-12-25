import CoreGraphics
import ReceiverKit
import TrackpadCore
import XCTest

final class InjectorTests: XCTestCase {
    let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
    // A second display to the right, shorter and lower: the union is an L shape.
    let side = CGRect(x: 1440, y: 300, width: 1024, height: 768)
    let flat = PointerCurve(sensitivity: 2, acceleration: 0, scrollSpeed: 1)

    func testClampKeepsPointsInsideAnyDisplay() {
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 700, y: 400), to: [main, side]), CGPoint(x: 700, y: 400))
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 2000, y: 1000), to: [main, side]), CGPoint(x: 2000, y: 1000))
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: -50, y: -10), to: [main, side]), CGPoint(x: 0, y: 0))
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 700, y: 5000), to: [main]), CGPoint(x: 700, y: 899))
        // Off the top of the side display, right of the main one: nearest point is on the side display.
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 1800, y: 100), to: [main, side]), CGPoint(x: 1800, y: 300))
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 3000, y: 500), to: [main, side]), CGPoint(x: 2463, y: 500))
        XCTAssertEqual(PointerPlanner.clamp(CGPoint(x: 5, y: 5), to: []), CGPoint(x: 5, y: 5))
    }

    func testMoveAppliesCurveAndClamps() {
        var p = PointerPlanner()
        let events = p.plan(.move(dx: 3, dy: -2), cursor: CGPoint(x: 100, y: 100), displays: [main], curve: flat, naturalScrolling: true)
        XCTAssertEqual(events, [.mouse(.mouseMoved, at: CGPoint(x: 106, y: 96), button: .left, clickState: 0, delta: CGVector(dx: 6, dy: -4))])

        let edge = p.plan(.move(dx: -100, dy: 0), cursor: CGPoint(x: 10, y: 10), displays: [main], curve: flat, naturalScrolling: true)
        XCTAssertEqual(edge, [.mouse(.mouseMoved, at: CGPoint(x: 0, y: 10), button: .left, clickState: 0, delta: CGVector(dx: -200, dy: 0))])
    }

    func testHigherSensitivityMovesFurtherAndSlowMovesStayPrecise() {
        let slow = PointerCurve(sensitivity: 1, acceleration: 2).apply(dx: 0.5, dy: 0)
        XCTAssertLessThan(slow.dx, 0.6, "a slow 0.5 pt move stays close to 1:1 even with full acceleration")
        let low = PointerCurve(sensitivity: 1, acceleration: 0.8).apply(dx: 5, dy: 0)
        let high = PointerCurve(sensitivity: 3, acceleration: 0.8).apply(dx: 5, dy: 0)
        XCTAssertGreaterThan(high.dx, low.dx)
        let accel = PointerCurve(sensitivity: 1, acceleration: 2)
        XCTAssertGreaterThan(accel.apply(dx: 20, dy: 0).dx / 20, accel.apply(dx: 1, dy: 0).dx / 1, "fast strokes gain more per point")
    }

    func testMoveWhileLeftHeldIsADrag() {
        var p = PointerPlanner()
        XCTAssertEqual(p.plan(.buttonDown(.left), cursor: CGPoint(x: 50, y: 50), displays: [main], curve: flat, naturalScrolling: true),
                       [.mouse(.leftMouseDown, at: CGPoint(x: 50, y: 50), button: .left, clickState: 1, delta: .zero)])
        XCTAssertEqual(p.plan(.buttonDown(.left), cursor: CGPoint(x: 50, y: 50), displays: [main], curve: flat, naturalScrolling: true), [],
                       "a repeated down is not posted twice")
        let drag = p.plan(.move(dx: 1, dy: 0), cursor: CGPoint(x: 50, y: 50), displays: [main], curve: flat, naturalScrolling: true)
        XCTAssertEqual(drag, [.mouse(.leftMouseDragged, at: CGPoint(x: 52, y: 50), button: .left, clickState: 0, delta: CGVector(dx: 2, dy: 0))])
        XCTAssertEqual(p.plan(.buttonUp(.left), cursor: CGPoint(x: 52, y: 50), displays: [main], curve: flat, naturalScrolling: true),
                       [.mouse(.leftMouseUp, at: CGPoint(x: 52, y: 50), button: .left, clickState: 1, delta: .zero)])
        XCTAssertEqual(p.plan(.buttonUp(.left), cursor: CGPoint(x: 52, y: 50), displays: [main], curve: flat, naturalScrolling: true), [])
        if case .mouse(let t, _, _, _, _)? = p.plan(.move(dx: 1, dy: 0), cursor: .zero, displays: [main], curve: flat, naturalScrolling: true).first {
            XCTAssertEqual(t, .mouseMoved)
        } else { XCTFail() }
    }

    func testClicksCarryClickStateAndBecomeRealEvents() throws {
        var p = PointerPlanner()
        let at = CGPoint(x: 300, y: 200)
        for (button, count, down, up) in [(MouseButton.left, 2, CGEventType.leftMouseDown, CGEventType.leftMouseUp),
                                          (.left, 3, .leftMouseDown, .leftMouseUp), (.right, 1, .rightMouseDown, .rightMouseUp)] {
            let planned = p.plan(.click(button, count: count), cursor: at, displays: [main], curve: flat, naturalScrolling: true)
            let cgButton: CGMouseButton = button == .left ? .left : .right
            XCTAssertEqual(planned, [.mouse(down, at: at, button: cgButton, clickState: Int64(count), delta: .zero),
                                     .mouse(up, at: at, button: cgButton, clickState: Int64(count), delta: .zero)])
            let events = planned.compactMap { $0.makeEvent() }
            XCTAssertEqual(events.map(\.type), [down, up])
            XCTAssertEqual(events.map { $0.getIntegerValueField(.mouseEventClickState) }, [Int64(count), Int64(count)])
            XCTAssertEqual(events[0].location, at)
        }
    }

    func testMoveEventCarriesDeltaFields() throws {
        let e = try XCTUnwrap(PlannedEvent.mouse(.mouseMoved, at: CGPoint(x: 10, y: 10), button: .left, clickState: 0,
                                                 delta: CGVector(dx: 6, dy: -4)).makeEvent())
        XCTAssertEqual(e.type, .mouseMoved)
        XCTAssertEqual(e.getIntegerValueField(.mouseEventDeltaX), 6)
        XCTAssertEqual(e.getIntegerValueField(.mouseEventDeltaY), -4)
    }

    func testScrollFollowsNaturalSettingInPixels() throws {
        var p = PointerPlanner()
        let curve = PointerCurve(scrollSpeed: 2)
        // Finger moves down 10 pt: natural scrolling gives a positive wheel delta.
        XCTAssertEqual(p.plan(.scroll(dx: 0, dy: 10), cursor: .zero, displays: [main], curve: curve, naturalScrolling: true),
                       [.scroll(vertical: 20, horizontal: 0)])
        XCTAssertEqual(p.plan(.scroll(dx: 3, dy: 10), cursor: .zero, displays: [main], curve: curve, naturalScrolling: false),
                       [.scroll(vertical: -20, horizontal: -6)])
    }

    func testSlowScrollsAddUpInsteadOfRoundingToNothing() throws {
        var p = PointerPlanner()
        let curve = PointerCurve(scrollSpeed: 1)
        let scrolls = (0..<12).flatMap { _ in
            p.plan(.scroll(dx: 0, dy: -0.25), cursor: .zero, displays: [main], curve: curve, naturalScrolling: true)
        }
        let total = scrolls.reduce(Int32(0)) { sum, e in
            if case .scroll(let v, _) = e { return sum + v } else { return sum }
        }
        XCTAssertEqual(total, -3, "twelve 0.25 pt finger moves scroll 3 pixels")
        XCTAssertEqual(scrolls.count, 3, "sub-pixel steps wait for a whole pixel")

        let e = try XCTUnwrap(PlannedEvent.scroll(vertical: 20, horizontal: -6).makeEvent())
        XCTAssertEqual(e.type, .scrollWheel)
        XCTAssertEqual(e.getIntegerValueField(.scrollWheelEventIsContinuous), 1, "pixel units")
        XCTAssertEqual(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), 20)
        XCTAssertEqual(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), -6)
    }

    func testDryRunLinesDescribeActions() {
        XCTAssertEqual(PointerAction.move(dx: 1.5, dy: -2).logDescription, "move dx=1.500 dy=-2.000")
        XCTAssertEqual(PointerAction.click(.right, count: 1).logDescription, "click right count=1")
        XCTAssertEqual(PointerAction.buttonUp(.left).logDescription, "up left")
    }
}
