#if os(iOS)
import UIKit
import XCTest

@MainActor
final class PencilNavigationFlow: XCTestCase {
    private func notebook() throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        let newBook = app.buttons["newNotebook"]
        XCTAssertTrue(newBook.waitForExistence(timeout: 10))
        newBook.tap()
        let title = app.textFields["notebookTitle"]
        title.tap()
        title.typeText("pencil studies")
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Pen"].waitForExistence(timeout: 8))
        return app
    }

    func testCircularToolkitSelectsToolsColorsAndWidths() throws {
        let app = try notebook()
        func openWheel() {
            let toolkit = app.buttons["Pencil toolkit"]
            XCTAssertTrue(toolkit.waitForExistence(timeout: 5))
            toolkit.tap()
            XCTAssertTrue(app.buttons["wheel-Pen"].waitForExistence(timeout: 5))
        }

        // Use the same contextual toolkit that the Pencil interaction presents.
        // Take its gallery screenshot over a real stroke made in this notebook.
        let paper = app.descendants(matching: .any)["pageCanvas"].firstMatch
        let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25))
        let end = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.31))
        start.press(forDuration: 0.05, thenDragTo: end)
        openWheel()
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Circular Pencil toolkit"
        capture.lifetime = .keepAlways
        add(capture)
        app.buttons["wheel-Highlight"].tap()
        XCTAssertTrue(app.buttons["Highlight"].isSelected)
        openWheel()
        app.buttons["wheel-Ink color"].tap()
        app.buttons["wheel-Rose"].tap()
        XCTAssertTrue((app.buttons["brushOptions"].value as? String)?.contains("Rose") == true)
        openWheel()
        app.buttons["wheel-Stroke width"].tap()
        app.buttons["wheel-Broad"].tap()
        XCTAssertTrue((app.buttons["brushOptions"].value as? String)?.contains("28") == true)
        openWheel()
        app.buttons["wheel-Stroke width"].tap()
        app.buttons["wheel-Brush options"].tap()
        XCTAssertTrue(app.buttons["inkWidth-broad"].isSelected)
        app.buttons["Done"].tap()
        XCTAssertFalse(app.buttons["wheel-Pen"].exists)
        XCTAssertEqual(paper.label, "Drawing surface, 1 stroke")
    }

    func testEndlessPaperExtendsAndOnlySavesEditedSpace() throws {
        let app = try notebook()
        func choose(_ mode: String) {
            app.buttons["Page settings"].tap()
            let option = app.descendants(matching: .any)[mode].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }

        choose("Endless paper")
        XCTAssertTrue(app.staticTexts["Endless paper"].waitForExistence(timeout: 5))
        let first = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        let second = app.descendants(matching: .any)["pageCanvas-2"].firstMatch
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.20))
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.86))
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        app.buttons["Hand"].tap()
        low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .slow, thenHoldForDuration: 0)
        app.buttons["Pen"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertEqual(second.frame.minY, first.frame.maxY, accuracy: 2)

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.70))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.74))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertEqual(first.label, "Drawing surface, 0 strokes")
        XCTAssertEqual(second.label, "Drawing surface, 1 stroke")
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Endless paper"
        capture.lifetime = .keepAlways
        add(capture)

        // Scroll farther into unused paper, then reopen the notebook.
        app.buttons["Hand"].tap()
        low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .slow, thenHoldForDuration: 0)
        app.buttons["Pen"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pageCanvas-3"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Notebooks"].tap()
        let book = app.descendants(matching: .any)["book-pencil studies"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 5))
        book.tap()
        XCTAssertTrue(app.staticTexts["Endless paper"].waitForExistence(timeout: 5))
        choose("Page by page")
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 5))
        app.buttons["Next page"].tap()
        let saved = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertEqual(saved.label, "Drawing surface, 1 stroke")
    }

    func testFingerScrollsThroughPageBoundaryWithPenSelected() throws {
        let app = try notebook()
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Write with Apple Pencil"].firstMatch.tap()
        app.buttons["Add page"].tap()
        let secondPage = app.descendants(matching: .any)["pageCanvas-2"].firstMatch
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 5))

        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.23))
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.82))
        high.press(forDuration: 0.05, thenDragTo: low, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 5))
        let firstPage = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        XCTAssertEqual(firstPage.label, "Drawing surface, 0 strokes")
        XCTAssertEqual(secondPage.label, "Drawing surface, 0 strokes")
        XCTAssertEqual(secondPage.frame.minY - firstPage.frame.maxY, 14, accuracy: 2)
        XCTAssertTrue(app.buttons["Pen"].isSelected)

        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["200%"].firstMatch.tap()
        let y = firstPage.frame.minY
        low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertLessThan(firstPage.frame.minY, y - 30)
        XCTAssertTrue(app.buttons["Pen"].isSelected)
    }
}
#endif
