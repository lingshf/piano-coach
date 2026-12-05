import XCTest

/// Finger numbers on the score (A25, docs/fingering.md): Key notes by default, a tap on a note sets its finger, the
/// mark survives a relaunch, and the practice ⋯ menu switches to All (more numbers) and Off (none).
@MainActor
final class FingeringUITests: XCTestCase {
    private var app: XCUIApplication!

    func testFingerNumbersShowEditPersistAndHide() {
        continueAfterFailure = false
        // The marks folder is kept across the relaunch; everything else starts fresh.
        let marksFolder = "uitest-fingering-\(UUID().uuidString)"
        app = XCUIApplication()
        app.launchArguments = [
            "-fakePiano", "NO", "-uiTestFreshData", "YES", "-uiTestFingeringDir", marksFolder,
        ]
        app.launch()
        openScale()

        // Key-note suggestions show by default: the scale starts on the thumb.
        let first = fingers.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 30), "no finger numbers on the score")
        let firstLabel = first.label
        XCTAssertTrue(firstLabel.hasPrefix("Finger "), firstLabel)
        let chosen = fingers.matching(NSPredicate(format: "label == 'Finger 1'")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "no suggested thumb")
        snapshot("70-fingering-suggested")
        let marked = fingers.matching(NSPredicate(format: "label == 'Finger 3' AND NOT (value == 'Suggested')"))
        let markedBefore = marked.count

        // Tap that note's finger number and choose the middle finger.
        chosen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tap(dialogButton("Finger 3"))
        XCTAssertTrue(waitFor { marked.count == markedBefore + 1 }, "the chosen finger is not shown")
        let markedAfter = marked.count
        snapshot("71-fingering-marked")

        // The mark is saved for this piece across a restart.
        app.terminate()
        app.launch()
        openScale()
        XCTAssertTrue(fingers.firstMatch.waitForExistence(timeout: 30), "no finger numbers after the relaunch")
        XCTAssertTrue(waitFor { marked.count == markedAfter }, "the mark was not kept: \(marked.count)")

        // ⋯ › Finger numbers › All shows a suggestion on every note, more than Key notes.
        let keyNotesCount = fingers.count
        tap(app.buttons["transportMore"])
        let picker = app.segmentedControls["fingeringToggle"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10), "no finger numbers choice in ⋯")
        tap(picker.buttons["All"])
        closeMore()
        XCTAssertTrue(
            waitFor { self.fingers.count > keyNotesCount }, "All shows no more numbers than Key notes: \(keyNotesCount)"
        )
        snapshot("72-fingering-all")

        // ⋯ › Finger numbers › Off hides them.
        tap(app.buttons["transportMore"])
        tap(picker.buttons["Off"])
        XCTAssertTrue(waitFor { !self.fingers.firstMatch.exists }, "the finger numbers did not hide")
        snapshot("73-fingering-hidden")
    }

    private var fingers: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "finger")
    }

    private func openScale() {
        app.openPiece("C Major Scale")
        app.startFromDetail()
    }

    /// Closes ⋯ by tapping outside it, so it no longer covers the score.
    private func closeMore() {
        let dismiss = app.otherElements["PopoverDismissRegion"].firstMatch
        if dismiss.exists {
            dismiss.tap()
        } else {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        }
        XCTAssertTrue(waitFor { !self.app.segmentedControls["fingeringToggle"].exists }, "⋯ stayed open")
    }

    /// The dialog's button, not a finger number with the same label.
    private func dialogButton(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'finger'", label)).firstMatch
    }

    private func waitFor(timeout: TimeInterval = 15, _ condition: @escaping () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return condition()
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "missing \(element)", file: file, line: line)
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
