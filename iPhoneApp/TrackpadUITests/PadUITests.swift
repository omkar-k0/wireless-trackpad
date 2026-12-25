import XCTest

/// Needs a receiver on the Mac: run it with --dry-run --auto-approve
/// --print-invite --invite-host 127.0.0.1 and pass its invite URL in
/// TRACKPAD_INVITE (via TEST_RUNNER_TRACKPAD_INVITE for xcodebuild).
final class PadUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testPairsConnectsThenDragsAndTaps() throws {
        guard let invite = ProcessInfo.processInfo.environment["TRACKPAD_INVITE"], !invite.isEmpty else {
            throw XCTSkip("TRACKPAD_INVITE is not set; no receiver to talk to")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-invite", invite]
        app.launch()

        let status = app.staticTexts["status"]
        XCTAssertTrue(status.waitForExistence(timeout: 20), "pad never appeared")
        let connected = NSPredicate(format: "label CONTAINS 'Connected'")
        expectation(for: connected, evaluatedWith: status)
        waitForExpectations(timeout: 15)

        let latency = app.staticTexts["latency"]
        expectation(for: NSPredicate(format: "label BEGINSWITH 'RTT p50 ' AND NOT (label CONTAINS '–')"), evaluatedWith: latency)
        waitForExpectations(timeout: 10)

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6))
        start.press(forDuration: 0.1, thenDragTo: end)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        // Let the last datagrams and a few pings land before the app is torn down.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(status.label.contains("Connected"), status.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "pad-connected"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
