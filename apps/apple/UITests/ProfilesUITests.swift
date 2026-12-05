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

        // A fresh install has one user and opens straight to Home, which says what to do first.
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.descendants(matching: .any)["homeEmpty"].waitForExistence(timeout: 10))
        snapshot("41-home-empty")

        // Adding a user needs no gate; profiles are managed in Settings.
        app.openSettings()
        XCTAssertTrue(app.buttons["editProfile-Me"].waitForExistence(timeout: 10), "Settings lists no profiles")
        tap(app.buttons["addProfile"])
        XCTAssertFalse(app.segmentedControls["profileMode"].exists, "the kid/adult choice is back")
        let nickname = app.textFields["profileNickname"]
        tap(nickname)
        nickname.typeText("Mia")
        tap(app.buttons["saveProfile"])
        XCTAssertTrue(app.buttons["editProfile-Mia"].waitForExistence(timeout: 10), "Mia was not added")

        tap(app.buttons["switchProfile"])
        XCTAssertTrue(app.navigationBars["Who is playing?"].waitForExistence(timeout: 10))
        snapshot("16-profile-picker")
        tap(app.buttons["profile-Mia"])
        // Every user starts on Home and gets the same library.
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 10))
        app.openPiece("C Major Scale")
        app.reveal(app.buttons["Connect piano"])
        tap(app.buttons["Connect piano"])
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])
        app.reveal(app.buttons["Right"])
        tap(app.buttons["Right"])
        app.reveal(app.buttons["practiceMore"])
        tap(app.buttons["practiceMore"])
        let goal = app.steppers.matching(NSPredicate(format: "label BEGINSWITH 'Goal'")).firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 10))
        goal.buttons.element(boundBy: 0).tap()
        goal.buttons.element(boundBy: 0).tap()
        tap(app.buttons["practiceMoreDone"])
        app.startFromDetail()
        XCTAssertTrue(app.buttons["demoToggle"].waitForExistence(timeout: 10), "the Demo toggle is missing")

        // One clean pass reaches a goal of one: three stars, a new best.
        playFromMenu("Play this piece")
        XCTAssertTrue(app.navigationBars["Practice report"].waitForExistence(timeout: 30), "the goal was not reached")
        let stars = app.descendants(matching: .any)["reportStars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        XCTAssertTrue(stars.label.contains("3 of 3 stars"), stars.label)
        XCTAssertTrue(app.descendants(matching: .any)["newBest"].exists, "the first stars are not a new best")
        XCTAssertTrue(app.descendants(matching: .any)["reportBestNote"].exists, "the report has no best-ever note")
        XCTAssertTrue(app.descendants(matching: .any)["reportTime"].exists, "the report shows no time")
        XCTAssertTrue(app.descendants(matching: .any)["reportAccuracy"].exists, "the report shows no accuracy")
        snapshot("17-report-stars")
        tap(app.buttons["reportBack"])

        let entries = app.descendants(matching: .any).matching(identifier: "historyEntry")
        app.openSection("history")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertTrue(waitForCount(entries, 1), "the session was not saved for Mia")
        let owner = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Mia's sessions")).firstMatch
        XCTAssertTrue(owner.waitForExistence(timeout: 5), "History does not name Mia")

        // Mia's session is not in the first user's history.
        tap(app.buttons["switchProfile"])
        tap(app.buttons["profile-Me"])
        app.openSection("history")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertEqual(entries.count, 0, "another user's session shows in this history")

        // Deleting asks again and names the profile and its history.
        app.openSettings()
        tap(app.buttons["editProfile-Mia"])
        tap(app.buttons["deleteProfile"])
        // A confirmation dialog's buttons keep their labels but not always identifiers.
        let confirm = app.buttons["Delete Mia and their history"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "deleting did not ask again and name Mia's history")
        snapshot("18-delete-profile")
        tap(confirm)
        XCTAssertTrue(app.buttons["editProfile-Me"].waitForExistence(timeout: 10))
        XCTAssertTrue(waitForCount(app.buttons.matching(identifier: "editProfile-Mia"), 0), "Mia was not deleted")
    }

    private func waitForCount(_ query: XCUIElementQuery, _ count: Int, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if query.count == count { return true }
            usleep(200_000)
        }
        return query.count == count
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
