import XCTest

/// Screenshots for review and QA (docs/ux.md Acceptance): Home, Library, Detail, Practice, Report and Settings,
/// in light and dark. They are kept as attachments named `<appearance>-<n>-<screen>` and exported by CI.
@MainActor
final class ScreenshotUITests: XCTestCase {
    private var app: XCUIApplication!

    func testScreensInLight() {
        captureScreens(appearance: "light")
    }

    func testScreensInDark() {
        captureScreens(appearance: "dark")
    }

    private func captureScreens(appearance: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-appearance", appearance, "-uiTestFreshData", "YES", "-fakePiano", "YES",
            "-uiTestLastPiece", "c-major-scale",
        ]
        app.launch()

        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 30), "the app did not open on Home")
        XCTAssertTrue(app.buttons["continuePiece"].waitForExistence(timeout: 30), "Home offers no piece")
        snapshot(appearance, "1-home")

        app.openLibrary()
        snapshot(appearance, "2-library")

        // A goal of one pass, so one scripted pass finishes the practice and opens the report.
        app.openPiece("C Major Scale")
        app.reveal(app.buttons["Connect piano"])
        tap(app.buttons["Connect piano"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])
        app.reveal(app.buttons["practiceMore"])
        tap(app.buttons["practiceMore"])
        let goal = app.steppers.matching(NSPredicate(format: "label BEGINSWITH 'Goal'")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 10), "no goal stepper")
        goal.buttons.element(boundBy: 0).tap()
        goal.buttons.element(boundBy: 0).tap()
        tap(app.buttons["practiceMoreDone"])
        snapshot(appearance, "3-detail")

        app.startFromDetail()
        XCTAssertTrue(app.buttons["demoToggle"].waitForExistence(timeout: 10), "the practice screen is incomplete")
        snapshot(appearance, "4-practice")

        tap(app.buttons["fakePianoMenu"])
        tap(app.buttons["Play this piece"])
        let stars = app.descendants(matching: .any)["reportStars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 30), "the report did not open")
        snapshot(appearance, "5-report")

        leaveReport()
        app.openSection("home")
        app.openSettings()
        snapshot(appearance, "6-settings")
    }

    /// Back to the piece detail: the report's Back, or Close and then the practice screen's back.
    private func leaveReport() {
        let back = app.buttons["reportBack"]
        if back.waitForExistence(timeout: 2) {
            tap(back)
        } else {
            tap(app.buttons["Close"])
            tap(app.buttons["practiceBack"])
        }
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 15) else {
            snapshot("missing", "line-\(line)")
            XCTFail("missing \(element)", file: file, line: line)
            return
        }
        let frame = element.frame
        if !frame.isEmpty, app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            element.tap()
        }
    }

    private func snapshot(_ appearance: String, _ screen: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(appearance)-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
