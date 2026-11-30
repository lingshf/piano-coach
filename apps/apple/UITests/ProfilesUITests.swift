import XCTest

/// Plain named users, each with their own history and stars (R9, docs/ux.md), from empty app data so the
/// journey does not depend on what other tests saved.
@MainActor
final class ProfilesUITests: XCTestCase {
    private var app: XCUIApplication!

    func testEachUserPractisesAndEarnsStarsInTheirOwnHistory() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshData", "YES", "-fakePiano", "YES"]
        app.launch()

        // A fresh install has one user and opens straight to the score list.
        XCTAssertTrue(textContaining("C Major Scale").waitForExistence(timeout: 30))

        // Adding a user needs no gate.
        tapToolbar("manageProfiles", label: "Profiles")
        tap(app.buttons["addProfile"])
        XCTAssertFalse(app.segmentedControls["profileMode"].exists, "the kid/adult choice is back")
        let nickname = app.textFields["profileNickname"]
        tap(nickname)
        nickname.typeText("Mia")
        tap(app.buttons["saveProfile"])
        XCTAssertTrue(app.buttons["editProfile-Mia"].waitForExistence(timeout: 10), "Mia was not added")
        tap(app.buttons["profilesDone"])

        tap(app.buttons["switchProfile"])
        XCTAssertTrue(app.navigationBars["Who is playing?"].waitForExistence(timeout: 10))
        snapshot("16-profile-picker")
        tap(app.buttons["profile-Mia"])
        // Every user gets the same library.
        XCTAssertTrue(app.navigationBars["Piano Coach"].waitForExistence(timeout: 10))

        tap(textContaining("C Major Scale"))
        tap(app.buttons["Connect piano"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])
        XCTAssertTrue(app.buttons["Demo"].exists, "the practice/demo picker is missing")
        tap(app.buttons["Right"])
        let goal = app.steppers.firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 10))
        goal.buttons.element(boundBy: 0).tap()
        goal.buttons.element(boundBy: 0).tap()
        tap(app.buttons["Start"])

        // One clean pass reaches a goal of one: three stars, a new best.
        playFromMenu("Play this piece")
        XCTAssertTrue(app.navigationBars["Practice report"].waitForExistence(timeout: 30), "the goal was not reached")
        let stars = app.descendants(matching: .any)["reportStars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        XCTAssertTrue(stars.label.contains("3 of 3 stars"), stars.label)
        XCTAssertTrue(app.descendants(matching: .any)["newBest"].exists, "the first stars are not a new best")
        snapshot("17-report-stars")
        tap(app.buttons["Close"])
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let entries = app.descendants(matching: .any).matching(identifier: "historyEntry")
        tap(app.buttons["History"])
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertTrue(waitForCount(entries, 1), "the session was not saved for Mia")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Mia's session is not in the first user's history.
        tap(app.buttons["switchProfile"])
        tap(app.buttons["profile-Me"])
        tap(app.buttons["History"])
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertEqual(entries.count, 0, "another user's session shows in this history")
    }

    private func waitForCount(_ query: XCUIElementQuery, _ count: Int, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if query.count == count { return true }
            usleep(200_000)
        }
        return query.count == count
    }

    /// On iPhone the toolbar keeps only some items and moves the rest into its "More" menu.
    private func tapToolbar(_ identifier: String, label: String) {
        let match = NSPredicate(format: "identifier == %@ OR label == %@", identifier, label)
        let item = app.buttons.matching(match).firstMatch
        if !item.waitForExistence(timeout: 5) {
            tap(app.buttons["More"])
        }
        tap(item)
    }

    private func textContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func playFromMenu(_ item: String) {
        tap(app.buttons["fakePianoMenu"])
        tap(app.buttons[item])
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 15) else {
            snapshot("missing-element-line-\(line)")
            let labels = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }.prefix(12)
            let buttons = app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }.prefix(12)
            XCTFail("missing \(element); texts \(Array(labels)); buttons \(Array(buttons))", file: file, line: line)
            return
        }
        let frame = element.frame
        if !frame.isEmpty, app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            element.tap()
        }
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
