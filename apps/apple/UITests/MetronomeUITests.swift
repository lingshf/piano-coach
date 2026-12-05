import XCTest

/// The metronome (spec/matching-rules.md R14): one on/off setting under More, off by default; with it on, wait
/// mode counts in one bar before the first pass, and a note played during the count-in ends it and is graded.
@MainActor
final class MetronomeUITests: XCTestCase {
    private var app: XCUIApplication!

    func testMetronomeCountsInWaitModeAndANoteEndsTheCountIn() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fakePiano", "NO", "-uiTestFreshData", "YES"]
        app.launch()

        app.openPiece("C Major Scale")
        // The right hand at 50 %: the count-in is one 4/4 bar at 40 beats per minute, six seconds.
        tapOnDetail(app.buttons["Right"])
        tapOnDetail(app.buttons["Tempo"])
        tapOnDetail(app.buttons["50 %"])
        tapOnDetail(app.buttons["Wait"])
        let more = app.buttons["practiceMore"]
        app.reveal(more)
        XCTAssertTrue(more.label.contains("Metronome off"), more.label)

        // More holds the one Metronome switch, off by default.
        tap(more)
        let metronome = app.switches["metronomeToggle"]
        XCTAssertTrue(metronome.waitForExistence(timeout: 10), "no Metronome switch under More")
        let sheetBar = app.navigationBars["More settings"]
        for _ in 0..<3 where !metronome.isHittable && sheetBar.exists {
            sheetBar.swipeUp()
        }
        XCTAssertEqual(metronome.value as? String, "0", "the metronome is not off by default")
        let inner = metronome.switches.firstMatch
        tap(inner.exists ? inner : metronome)
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: metronome)
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 5), .completed, "the metronome did not switch on")
        snapshot("70-metronome-setting")
        tap(app.buttons["practiceMoreDone"])
        app.reveal(more)
        XCTAssertTrue(more.label.contains("Metronome on"), more.label)

        // Start counts in; the first note, played during the count-in, ends it and is graded.
        app.startFromDetail()
        let countIn = app.staticTexts["waitCountIn"]
        XCTAssertTrue(countIn.waitForExistence(timeout: 10), "wait mode did not count in with the metronome on")
        snapshot("71-wait-count-in")
        tap(app.buttons["C4"])
        let right = app.staticTexts.matching(NSPredicate(format: "label == 'Right'")).firstMatch
        XCTAssertTrue(right.waitForExistence(timeout: 10), "the note played during the count-in was not graded")
        XCTAssertFalse(countIn.exists, "the note did not end the count-in")
    }

    private func tapOnDetail(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        app.reveal(element)
        tap(element, file: file, line: line)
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
