import XCTest

/// Profiles, the parent gate, kid mode and stars (D11, R9, docs/ux.md), from empty app data so the
/// journey does not depend on what other tests saved.
@MainActor
final class ProfilesUITests: XCTestCase {
    private var app: XCUIApplication!

    func testKidProfilePractisesAndEarnsStarsInItsOwnHistory() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshData", "YES", "-fakePiano", "YES"]
        app.launch()

        // A fresh install has one adult profile and opens straight to the score list.
        XCTAssertTrue(textContaining("C Major Scale").waitForExistence(timeout: 30))

        // Adding a profile is behind the parent gate.
        tapToolbar("parentArea", label: "Parent area")
        answerGate()
        tap(app.buttons["addProfile"])
        let nickname = app.textFields["profileNickname"]
        tap(nickname)
        nickname.typeText("Mia")
        tap(app.buttons["saveProfile"])
        XCTAssertTrue(app.buttons["editProfile-Mia"].waitForExistence(timeout: 10), "Mia was not added")
        tap(app.buttons["parentAreaDone"])

        tap(app.buttons["switchProfile"])
        XCTAssertTrue(app.navigationBars["Who is playing?"].waitForExistence(timeout: 10))
        snapshot("16-profile-picker")
        tap(app.buttons["profile-Mia"])
        XCTAssertTrue(app.navigationBars["Hi, Mia!"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["continue"].exists, "a new profile has nothing to continue")
        snapshot("17-kid-home")

        // Connecting the piano is for grown-ups too.
        tapToolbar("Connect piano", label: "Connect piano")
        answerGate()
        tap(app.buttons["source.Fake Piano"])
        tap(app.buttons["Done"])

        tap(textContaining("C Major Scale"))
        tap(app.buttons["Right"])
        tap(app.buttons["kidStart"])
        XCTAssertTrue(app.buttons["kidEnd"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Demo"].exists, "kid mode shows the adult mode picker")
        // Kid key targets are at least 56 pt (docs/ux.md), black keys included.
        for key in ["C4", "C♯4"] {
            let frame = app.buttons[key].firstMatch.frame
            XCTAssertGreaterThanOrEqual(frame.width, 56, "\(key) is \(frame.width) pt wide")
            XCTAssertGreaterThanOrEqual(frame.height, 56, "\(key) is \(frame.height) pt tall")
        }
        snapshot("18-kid-practice")

        // One clean pass is the kid goal: three stars, a new best.
        playFromMenu("Play this piece")
        let stars = app.descendants(matching: .any)["resultStars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 30), "the kid result did not show")
        XCTAssertEqual(stars.label, "3 of 3 stars")
        XCTAssertTrue(app.descendants(matching: .any)["newBest"].exists)
        // Let the stars finish popping in (350 ms each) so the frame shows all of them.
        sleep(2)
        snapshot("19-kid-result")
        tap(app.buttons["resultDone"])
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["continue"].waitForExistence(timeout: 10), "the session was not saved for Mia")

        // Mia's session is not in the adult profile's history.
        tap(app.buttons["switchProfile"])
        tap(app.buttons["profile-Me"])
        tap(app.buttons["History"])
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        let entries = app.descendants(matching: .any).matching(identifier: "historyEntry")
        XCTAssertEqual(entries.count, 0, "another profile's session shows in this history")
    }

    /// Parent level hiding (docs/ux.md): behind the gate a parent switches a level off for one kid, saved
    /// together with the name; that kid's home leaves the shelf out until it is switched back on.
    func testParentHidesALevelFromOneKidsShelves() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestFreshData", "YES", "-fakePiano", "YES"]
        app.launch()
        XCTAssertTrue(textContaining("C Major Scale").waitForExistence(timeout: 30))

        tapToolbar("parentArea", label: "Parent area")
        answerGate()
        tap(app.buttons["addProfile"])
        let nickname = app.textFields["profileNickname"]
        tap(nickname)
        nickname.typeText("Mia")
        tap(app.buttons["saveProfile"])
        setLevel(2, shown: false, for: "Mia", renameTo: "Mia2")
        tap(app.buttons["parentAreaDone"])

        tap(app.buttons["switchProfile"])
        tap(app.buttons["profile-Mia2"])
        XCTAssertTrue(app.navigationBars["Hi, Mia2!"].waitForExistence(timeout: 10), "the name was not saved")
        XCTAssertTrue(textContaining("1 · Starter").waitForExistence(timeout: 10))
        XCTAssertTrue(textContaining("Late Elementary").exists)
        XCTAssertFalse(textContaining("2 · Elementary").exists, "the hidden level is still on the shelves")
        snapshot("34-kid-level-hidden")

        // Switching it back on from the kid's own home brings the shelf back without leaving it.
        tapToolbar("parentArea", label: "Parent area")
        answerGate()
        setLevel(2, shown: true, for: "Mia2", renameTo: nil)
        tap(app.buttons["parentAreaDone"])
        XCTAssertTrue(app.navigationBars["Hi, Mia2!"].waitForExistence(timeout: 10))
        XCTAssertTrue(textContaining("2 · Elementary").waitForExistence(timeout: 10), "the level did not come back")
        snapshot("35-kid-level-shown")
    }

    /// Opens the profile in the parent area, switches its level shelf on or off (and renames it) and saves.
    private func setLevel(_ level: Int, shown: Bool, for name: String, renameTo newName: String?) {
        tap(app.buttons["editProfile-\(name)"])
        if let newName {
            let field = app.textFields["profileNickname"]
            tap(field)
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: name.count) + newName)
        }
        let toggle = app.switches["showLevel-\(level)"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "no level toggles")
        for _ in 0..<6 where !toggle.isHittable {
            app.swipeUp()
        }
        XCTAssertEqual(toggle.value as? String, shown ? "0" : "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, shown ? "1" : "0", "the toggle did not switch")
        tap(app.buttons["saveProfile"])
        XCTAssertTrue(
            app.buttons["editProfile-\(newName ?? name)"].waitForExistence(timeout: 10), "the profile was not saved")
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

    private func answerGate() {
        let question = app.staticTexts["gateQuestion"]
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        let numbers = question.label.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        XCTAssertEqual(numbers.count, 2, "unexpected gate question \(question.label)")
        let field = app.textFields["gateAnswer"]
        tap(field)
        field.typeText(String(numbers.reduce(0, +)))
        tap(app.buttons["gateContinue"])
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
