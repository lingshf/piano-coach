import XCTest

/// End-to-end practice, disconnect/reconnect and demo-out, driven by the fake piano (no hardware).
/// Screenshots are kept as test attachments; CI exports them as an artifact.
@MainActor
final class FakePianoUITests: XCTestCase {
    private var app: XCUIApplication!

    func testPracticeDisconnectAndDemoWithFakePiano() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fakePiano", "YES"]
        app.launch()

        let scale = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'C Major Scale'")).firstMatch
        XCTAssertTrue(scale.waitForExistence(timeout: 30))
        scale.tap()

        // Connect the fake piano the way a player connects a real one.
        tap(app.buttons["Connect piano"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])

        tap(app.buttons["Right"])
        tap(app.buttons["Start"])
        XCTAssertTrue(app.staticTexts["Pass 1 · Clean in a row 0/3"].waitForExistence(timeout: 10))

        // One pass with a wrong note: the streak stays at 0 and pass 2 begins.
        playFromMenu("Play this piece (1 wrong note)")
        XCTAssertTrue(app.staticTexts["Pass 2 · Clean in a row 0/3"].waitForExistence(timeout: 30))
        snapshot("1-practice-after-wrong-note")

        // Pull the cable: practice pauses.
        playFromMenu("Unplug")
        let banner = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Piano disconnected'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        snapshot("2-disconnected")

        // Plug back in, reconnect by hand (never automatic), choose it for the demo too, and resume.
        playFromMenu("Plug in")
        tap(app.buttons["Reconnect"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.descendants(matching: .any)["Fake Piano (demo out)"].firstMatch)
        snapshot("3a-devices-fake-piano-selected")
        tap(app.buttons["Done"])
        tap(app.buttons["Resume"])

        // A clean pass after reconnecting counts.
        playFromMenu("Play this piece")
        XCTAssertTrue(app.staticTexts["Pass 3 · Clean in a row 1/3"].waitForExistence(timeout: 30))
        snapshot("3-practice-clean-pass")

        // The demo plays through the fake piano, which records the notes it receives.
        tap(app.buttons["Demo"])
        tap(app.buttons["Play"])
        let status = app.staticTexts["fakePianoStatus"]
        let received = NSPredicate(format: "label MATCHES %@", ".*received [1-9][0-9]*.*")
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: received, object: status)], timeout: 20)
        snapshot("4-demo-through-fake-piano")
        XCTAssertEqual(result, .completed, "the fake piano received no demo notes: \(status.label)")
        tap(app.buttons["Stop"])
    }

    /// Tempo mode (R6): the fake piano starts the session, plays every event on its beat plus one wrong
    /// note, and the report shows the timing stats.
    func testTempoModeWithFakePiano() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fakePiano", "YES"]
        app.launch()

        let scale = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'C Major Scale'")).firstMatch
        XCTAssertTrue(scale.waitForExistence(timeout: 30))
        scale.tap()
        tap(app.buttons["Connect piano"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])
        tap(app.buttons["Right"])

        let toggle = app.switches["tempoToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        // The switch sits at the trailing end; tapping the label does not flip it.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1", "tempo mode did not turn on")

        playFromMenu("Play this piece in time (1 wrong note)")
        let status = app.staticTexts["tempoStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        sleep(4)
        snapshot("5-tempo-practice")

        let report = app.navigationBars["Tempo report"]
        XCTAssertTrue(report.waitForExistence(timeout: 60), "tempo practice did not finish: \(status.label)")
        snapshot("6-tempo-report")
        XCTAssertTrue(app.staticTexts["Missed"].exists)
        let wrong = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Wrong notes'"))
        XCTAssertTrue(wrong.firstMatch.exists)
    }

    private func playFromMenu(_ item: String) {
        tap(app.buttons["fakePianoMenu"])
        tap(app.buttons[item])
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "missing \(element)", file: file, line: line)
        if element.isHittable {
            element.tap()
        } else {
            // SwiftUI Menu labels can refuse the scroll-to-visible step of tap(); they are already on screen.
            let frame = element.frame
            XCTAssertTrue(
                app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)),
                "off screen: \(element)", file: file, line: line)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
