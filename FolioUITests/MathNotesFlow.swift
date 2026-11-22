#if os(iOS)
import UIKit
import XCTest

@MainActor
final class MathNotesFlow: XCTestCase {
    func testWrittenEqualsOffersAnInlineResultAndSavesIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        let create = app.buttons["newNotebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let title = app.textFields["notebookTitle"]
        title.tap()
        title.typeText("Math practice")
        app.buttons["Create"].tap()
        let paper = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 8))

        func line(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
            let end = paper.coordinate(withNormalizedOffset: CGVector(dx: x2, dy: y2))
            start.press(forDuration: 0.03, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        }
        // 7 + 7 =. Every stroke goes through the same canvas as handwriting.
        line(0.240, 0.31, 0.270, 0.31)
        line(0.270, 0.31, 0.248, 0.352)
        line(0.292, 0.332, 0.319, 0.332)
        line(0.306, 0.322, 0.306, 0.342)
        line(0.341, 0.31, 0.372, 0.31)
        line(0.372, 0.31, 0.349, 0.352)
        line(0.396, 0.327, 0.425, 0.327)
        line(0.397, 0.337, 0.425, 0.337)

        let suggestion = app.buttons["insertHandwrittenMath"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 12))
        let needsReview = suggestion.label == "Review math"
        if !needsReview { XCTAssertEqual(suggestion.label, "Insert result 14") }
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Handwritten math suggestion"
        capture.lifetime = .keepAlways
        add(capture)
        suggestion.tap()
        if needsReview {
            let answer = app.staticTexts["mathAnswer"]
            XCTAssertTrue(answer.waitForExistence(timeout: 5))
            XCTAssertEqual(answer.label, "= 14")
            app.buttons["insertMathResult"].tap()
        }
        XCTAssertFalse(suggestion.exists)
        app.buttons["Notebooks"].tap()
        let notebook = app.descendants(matching: .any)["book-Math practice"].firstMatch
        XCTAssertTrue(notebook.waitForExistence(timeout: 6))
        notebook.tap()
        app.buttons["Text"].tap()
        app.placeText(x: 0.450, y: 0.334)
        XCTAssertEqual(app.textViews["inlineText"].value as? String, "14")
    }
}
#endif
