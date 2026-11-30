import XCTest

/// Home (docs/ux.md Navigation): the last piece is one tap away and today's practice time shows against the goal.
@MainActor
final class HomeUITests: XCTestCase {
    /// Launch, then continue the last piece in at most two taps (here one: Continue on Home).
    func testContinueTheLastPieceInTwoTaps() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-fakePiano", "NO", "-uiTestFreshData", "YES", "-uiTestLastPiece", "c-major-scale",
        ]
        app.launch()

        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 30), "the app did not open on Home")
        let continuePiece = app.buttons["continuePiece"]
        XCTAssertTrue(continuePiece.waitForExistence(timeout: 30), "Home offers no piece to continue")
        XCTAssertTrue(continuePiece.label.contains("C Major Scale"), continuePiece.label)
        let today = app.descendants(matching: .any)["todayProgress"].firstMatch
        XCTAssertTrue(today.exists, "Home does not show today's practice time")
        XCTAssertTrue(today.label.contains("5 min"), today.label)
        XCTAssertTrue(app.buttons["pianoStatus"].exists, "the piano status is not in the toolbar")
        XCTAssertTrue(app.buttons["switchProfile"].exists, "the profile is not in the toolbar")
        XCTAssertTrue(app.buttons["openSettings"].exists, "Settings is not in the toolbar")
        snapshot(app, "40-home")

        continuePiece.tap()
        XCTAssertTrue(
            app.scrollViews["scoreScroll"].firstMatch.waitForExistence(timeout: 30), "the last piece did not open")
    }

    /// The piano status in the toolbar says there is no piano and offers to connect one.
    func testThePianoStatusOffersToConnect() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fakePiano", "YES", "-uiTestFreshData", "YES"]
        app.launch()

        let status = app.buttons["pianoStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 30))
        XCTAssertTrue(status.label.contains("No piano"), status.label)
        status.tap()
        let action = app.buttons["pianoStatusAction"]
        XCTAssertTrue(action.waitForExistence(timeout: 10), "the status popover did not open")
        snapshot(app, "42-piano-status")
        action.tap()
        XCTAssertTrue(app.buttons["source.Fake Piano"].waitForExistence(timeout: 10), "the piano list did not open")
        app.buttons["source.Fake Piano"].tap()
        app.buttons["Done"].tap()
        let connected = NSPredicate(format: "label CONTAINS 'Fake Piano'")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: connected, object: status)], timeout: 10),
            .completed, "the status does not name the connected piano: \(status.label)")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
