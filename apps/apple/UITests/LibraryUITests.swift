import XCTest

/// The song library (docs/ux.md "Library"): level sections, both titles, and one search box for Chinese,
/// English and pinyin initials.
@MainActor
final class LibraryUITests: XCTestCase {
    func testSearchFindsAPieceByItsPinyinInitials() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fakePiano", "NO"]
        app.launch()

        XCTAssertTrue(app.staticTexts["C Major Scale"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["C大调音阶"].exists, "the other-language title is missing")
        snapshot(app, "30-library")

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("mlh")
        XCTAssertTrue(app.staticTexts["Jasmine Flower"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["茉莉花"].exists)
        XCTAssertFalse(app.staticTexts["C Major Scale"].exists, "search did not filter")
        snapshot(app, "31-library-search")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
