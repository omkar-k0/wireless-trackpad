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
        app.launchArguments = ["-uitest", "-resetPadTheme", "-invite", invite]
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

    /// Intent: the pad's look can be customised and the choice survives a
    /// relaunch (task ask: "customize the same by colours and all").
    /// The invite's token works once, so this reuses the Mac the pairing test
    /// stored earlier in the run (named to sort after it) and pairs only when
    /// the phone holds no Mac.
    func testThemeCustomisationAppliesAndSurvivesRelaunch() throws {
        guard let invite = ProcessInfo.processInfo.environment["TRACKPAD_INVITE"], !invite.isEmpty else {
            throw XCTSkip("TRACKPAD_INVITE is not set; no receiver to talk to")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uitest", "-resetPadTheme"]
        app.launch()
        let pad = app.otherElements["pad"]
        let pairing = app.staticTexts["Pair with your Mac"]
        XCTAssertTrue(pad.waitForExistence(timeout: 10) || pairing.exists, "neither the pad nor pairing appeared")
        if !pad.exists {
            app.terminate()
            app.launchArguments = ["-uitest", "-resetPadTheme", "-invite", invite]
            app.launch()
        }
        let status = app.staticTexts["status"]
        XCTAssertTrue(status.waitForExistence(timeout: 20), "pad never appeared")
        expectation(for: NSPredicate(format: "label CONTAINS 'Connected'"), evaluatedWith: status)
        waitForExpectations(timeout: 15)
        attach(app, "pad-default")

        openCustomise(app)
        attach(app, "customise-default")
        app.buttons["preset-Midnight"].tap()
        XCTAssertTrue(app.buttons["preset-Midnight"].isSelected)
        let info = app.switches["toggleInfo"]
        for _ in 0..<4 where !info.isHittable { app.swipeUp() }
        let knob = info.switches.firstMatch
        (knob.exists ? knob : info).tap()
        XCTAssertEqual(info.value as? String, "0", "the info switch turned off")
        attach(app, "customise-midnight")
        app.buttons["customiseDone"].tap()

        XCTAssertTrue(app.otherElements["pad"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["status"].exists, "hiding the info hides the status line")
        attach(app, "pad-midnight")

        // A relaunch without -invite opens the stored Mac's pad with the saved theme.
        app.terminate()
        app.launchArguments = ["-uitest"]
        app.launch()
        XCTAssertTrue(app.otherElements["pad"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["status"].exists, "the hidden info stays hidden after relaunch")
        openCustomise(app)
        XCTAssertTrue(app.buttons["preset-Midnight"].isSelected, "Midnight is still the chosen theme")

        let reset = app.buttons["resetTheme"]
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.buttons["preset-Graphite"].isSelected)
        app.buttons["customiseDone"].tap()
        XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 5), "reset brings the info back")
    }

    private func openCustomise(_ app: XCUIApplication) {
        app.buttons["Options"].tap()
        app.buttons["Customise Pad…"].tap()
        XCTAssertTrue(app.buttons["customiseDone"].waitForExistence(timeout: 5), "customise screen never opened")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
