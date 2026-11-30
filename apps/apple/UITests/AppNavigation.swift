import XCTest

/// Moving between the top-level destinations (docs/ux.md Navigation). On iPhone the sidebar is one step back from
/// the screen shown, behind any open piece; on iPad it is beside it.
@MainActor
extension XCUIApplication {
    /// Opens Home, Library or History from the sidebar (`sidebar.home`, `sidebar.library`, `sidebar.history`).
    func openSection(_ section: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = descendants(matching: .any)["sidebar.\(section)"].firstMatch
        // The first top-level screen shows once the profiles are read.
        _ = row.waitForExistence(timeout: 2) || buttons["openSettings"].waitForExistence(timeout: 30)
        for _ in 0..<4 where !(row.exists && row.isHittable) {
            let back = navigationBars.buttons.element(boundBy: 0)
            guard back.waitForExistence(timeout: 5) else { break }
            back.tap()
            _ = row.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no sidebar row \(section)", file: file, line: line)
        row.tap()
    }

    /// Opens the Library, unless it is already showing, and waits for its search field.
    func openLibrary(file: StaticString = #filePath, line: UInt = #line) {
        if !(navigationBars["Library"].exists && searchFields.firstMatch.exists) {
            openSection("library", file: file, line: line)
        }
        XCTAssertTrue(
            searchFields.firstMatch.waitForExistence(timeout: 30), "the Library did not open", file: file, line: line)
    }

    /// Opens Settings with the toolbar button every top-level screen has.
    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        let button = buttons["openSettings"]
        XCTAssertTrue(button.waitForExistence(timeout: 30), "no Settings button", file: file, line: line)
        button.tap()
        XCTAssertTrue(
            navigationBars["Settings"].waitForExistence(timeout: 10), "Settings did not open", file: file, line: line)
    }
}
