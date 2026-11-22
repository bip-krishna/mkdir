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

    func testFingerPansZoomedPaperAndTurnsPagesWithPenSelected() throws {
        let app = try notebook()
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Write with Apple Pencil"].firstMatch.tap()
        app.buttons["Add page"].tap()
        let paper = app.descendants(matching: .any)["pageCanvas"].firstMatch
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.52))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.76))
        center.press(forDuration: 0.05, thenDragTo: lower)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 5))
        XCTAssertEqual(paper.label, "Drawing surface, 0 strokes")

        app.buttons["Page settings"].tap()
        let zoom = app.descendants(matching: .any)["200%"].firstMatch
        if !zoom.exists { app.descendants(matching: .any)["Page zoom"].firstMatch.tap() }
        zoom.tap()
        let originalY = paper.frame.minY
        lower.press(forDuration: 0.05, thenDragTo: center)
        XCTAssertTrue(app.buttons["Pen"].isSelected)
        XCTAssertEqual(paper.label, "Drawing surface, 0 strokes")
        XCTAssertLessThan(paper.frame.minY, originalY - 30)
    }
}
#endif
