import XCTest

@MainActor
final class ScrapbookFlow: XCTestCase {
    func testPaperTrayCreatesGridNotebookOnBookshelf() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()

        let paperTray = app.descendants(matching: .any)["shelf-paper"].firstMatch
        XCTAssertTrue(paperTray.waitForExistence(timeout: 12))
        #if os(iOS)
        XCTAssertLessThanOrEqual(paperTray.frame.maxX, app.frame.maxX - 8,
                                 "All three shelf destinations should fit before the first tap.")
        #endif
        paperTray.activate()
        let grid = app.buttons["paper-grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        grid.activate()

        let title = app.textFields["notebookTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.activate()
        title.enter("paper trail")
        app.buttons["Create"].activate()
        let surface = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 8))

        app.terminate()
        app.launchNotebookWindow()
        let linked = app.descendants(matching: .any)["shelf-linked"].firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 10))
        linked.activate()
        XCTAssertTrue(app.staticTexts["Link your first PDF"].waitForExistence(timeout: 5))
        let notebook = app.descendants(matching: .any)["book-paper trail"].firstMatch
        XCTAssertFalse(notebook.exists)
        app.descendants(matching: .any)["shelf-library"].firstMatch.activate()
        XCTAssertTrue(notebook.waitForExistence(timeout: 5))
        notebook.activate()
        XCTAssertTrue(surface.waitForExistence(timeout: 8))
        XCTAssertEqual(surface.value as? String, "Grid paper")
    }
}
