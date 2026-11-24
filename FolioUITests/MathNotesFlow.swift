#if os(iOS)
import UIKit
import XCTest

@MainActor
final class MathNotesFlow: XCTestCase {
    func testWrittenEqualsOffersAnInlineResultAndSavesItAsInk() throws {
        let (app, paper) = try notebook()
        // 7 + 7 =. Every stroke goes through the same canvas as handwriting.
        line(on: paper, 0.240, 0.31, 0.270, 0.31)
        line(on: paper, 0.270, 0.31, 0.248, 0.352)
        line(on: paper, 0.292, 0.332, 0.319, 0.332)
        line(on: paper, 0.306, 0.322, 0.306, 0.342)
        line(on: paper, 0.396, 0.327, 0.425, 0.329)
        line(on: paper, 0.341, 0.31, 0.372, 0.31)
        line(on: paper, 0.372, 0.31, 0.349, 0.352)
        line(on: paper, 0.397, 0.337, 0.425, 0.339)

        let suggestion = app.buttons["insertHandwrittenMath"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 12))
        let needsReview = suggestion.label == "Review math"
        if !needsReview { XCTAssertEqual(suggestion.label, "Insert result 14") }
        suggestion.tap()
        if needsReview {
            let answer = app.staticTexts["mathAnswer"]
            XCTAssertTrue(answer.waitForExistence(timeout: 5))
            XCTAssertEqual(answer.label, "= 14")
            app.buttons["insertMathResult"].tap()
        }
        XCTAssertFalse(suggestion.exists)
        capture("Handwritten answer", app: app)

        reopen(app)
        XCTAssertTrue(waitForMath("Answer 14", on: paper))
        app.buttons["Erase"].tap()
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.306, dy: 0.332)).tap()
        app.buttons["Pen"].tap()
        line(on: paper, 0.292, 0.332, 0.319, 0.332)
        XCTAssertTrue(waitForMath("Answer 0", on: paper), "Rewriting + as − should replace the accepted answer.")
        capture("Updated handwritten answer", app: app)
        lasso(on: app, x: 0.452, y: 0.334)
        XCTAssertTrue(app.buttons["Delete selected ink"].waitForExistence(timeout: 6))
    }

    func testPreservesAHandwrittenDecimalPoint() throws {
        let (app, paper) = try notebook()
        // 7.7 + 7, with a small point between the first two sevens.
        for x in [0.238, 0.290, 0.386] {
            line(on: paper, x, 0.309, x + 0.031, 0.310)
            line(on: paper, x + 0.031, 0.310, x + 0.009, 0.352)
        }
        line(on: paper, 0.275, 0.350, 0.277, 0.350)
        line(on: paper, 0.337, 0.330, 0.364, 0.332)
        line(on: paper, 0.350, 0.320, 0.350, 0.343)
        equals(on: paper, x: 0.438)

        let suggestion = app.buttons["insertHandwrittenMath"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 12))
        if suggestion.label == "Review math" {
            suggestion.tap()
            let result = app.staticTexts["mathAnswer"]
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            XCTAssertEqual(result.label, "= 14.7")
            app.buttons["insertMathResult"].tap()
        } else {
            XCTAssertEqual(suggestion.label, "Insert result 14.7")
            suggestion.tap()
        }
        XCTAssertTrue(waitForMath("Answer 14.7", on: paper))
        capture("Handwritten decimal recognized", app: app)
    }

    func testWrittenEquationOffersPlotAndAddsItToPage() throws {
        let (app, paper) = try notebook()
        // y = x. The last stroke arrives after both strokes of the equals sign.
        line(on: paper, 0.241, 0.314, 0.260, 0.337)
        line(on: paper, 0.277, 0.314, 0.246, 0.361)
        equals(on: paper, x: 0.298)
        line(on: paper, 0.355, 0.318, 0.385, 0.349)
        line(on: paper, 0.384, 0.318, 0.355, 0.349)

        let plot = app.buttons["plotHandwrittenMath"]
        let review = app.buttons["insertHandwrittenMath"]
        let action = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["plotHandwrittenMath", "insertHandwrittenMath"])).firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 12))
        capture("Plot suggestion", app: app)
        if plot.exists {
            plot.tap()
        } else {
            XCTAssertEqual(review.label, "Review math")
            review.tap()
            let expression = app.staticTexts["mathPlotExpression"]
            XCTAssertTrue(expression.waitForExistence(timeout: 5))
            XCTAssertEqual(expression.label, "y = x")
            app.buttons["insertMathPlot"].tap()
        }
        XCTAssertFalse(plot.exists)
        capture("Graph on the notebook page", app: app)

        reopen(app)
        XCTAssertTrue(waitForMath("Graph y = x", on: paper))
        line(on: paper, 0.332, 0.331, 0.349, 0.331)
        XCTAssertTrue(waitForMath("Graph y = -x", on: paper), "A new minus sign should reverse the accepted graph.")
        capture("Updated graph", app: app)
        // The center of both axes is 102 page points from the graph origin.
        lasso(on: app, x: 0.424, y: 0.515)
        XCTAssertTrue(app.buttons["Delete selected ink"].waitForExistence(timeout: 6))
    }

    func testFingersMoveAndZoomHandwrittenPlotOnPageWithPenSelected() throws {
        let (app, paper) = try notebook()
        // Two quick strokes for v, followed by a slanted capital T.
        line(on: paper, 0.239, 0.315, 0.254, 0.347)
        line(on: paper, 0.254, 0.347, 0.278, 0.314)
        equals(on: paper, x: 0.299)
        line(on: paper, 0.350, 0.312, 0.399, 0.310)
        line(on: paper, 0.375, 0.312, 0.367, 0.349)

        let plot = app.buttons["plotHandwrittenMath"]
        let review = app.buttons["insertHandwrittenMath"]
        let firstAction = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["plotHandwrittenMath", "insertHandwrittenMath"])).firstMatch
        XCTAssertTrue(firstAction.waitForExistence(timeout: 12))
        if plot.exists {
            plot.tap()
        } else {
            review.tap()
            let alternative = app.buttons.matching(NSPredicate(format: "label MATCHES[c] %@", "Use reading v *= *t")).firstMatch
            if alternative.exists { alternative.tap() }
            app.buttons["insertMathPlot"].tap()
        }
        XCTAssertTrue(waitForMath("Graph v = t", on: paper))
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Write with Apple Pencil"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let graph = app.descendants(matching: .any)["inlinePlot"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        XCTAssertEqual(graph.value as? String, "Axis range ±10")
        let initial = graph.frame
        let strokeCount = canvas.label
        let middle = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 67, dy: 53)))
        XCTAssertEqual(graph.frame.minX - initial.minX, 67, accuracy: 4)
        XCTAssertEqual(graph.frame.minY - initial.minY, 53, accuracy: 4)
        XCTAssertEqual(canvas.label, strokeCount)
        graph.pinch(withScale: 1.8, velocity: 1.4)
        let zoomedValue = try XCTUnwrap(graph.value as? String)
        let smaller = try XCTUnwrap(Double(zoomedValue.replacingOccurrences(of: "Axis range ±", with: "")))
        XCTAssertLessThan(smaller, 9.5)
        graph.pinch(withScale: 0.7, velocity: -1)
        let larger = try XCTUnwrap(Double((graph.value as? String ?? "").replacingOccurrences(of: "Axis range ±", with: "")))
        XCTAssertGreaterThan(larger, smaller)
        let saved = graph.value as? String
        // Page padding and scroll offset can change when reopening the editor.
        let savedX = (graph.frame.minX - canvas.frame.minX) / canvas.frame.width
        let savedY = (graph.frame.minY - canvas.frame.minY) / canvas.frame.height
        XCTAssertTrue(app.buttons["Pen"].isSelected)
        XCTAssertFalse(app.buttons["savePlotZoom"].exists)
        capture("Moving and zooming a graph on the page", app: app)
        app.buttons["Undo"].tap()
        XCTAssertEqual(graph.value as? String, zoomedValue)
        app.buttons["Redo"].tap()
        XCTAssertEqual(graph.value as? String, saved)
        reopen(app)
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        XCTAssertEqual(graph.value as? String, saved)
        XCTAssertEqual((graph.frame.minX - canvas.frame.minX) / canvas.frame.width, savedX, accuracy: 0.003)
        XCTAssertEqual((graph.frame.minY - canvas.frame.minY) / canvas.frame.height, savedY, accuracy: 0.003)

        let onPageRange = try XCTUnwrap(graph.value as? String)
        let onPageFrame = graph.frame
        // A finger tap opens the full graph while the Pencil tool remains selected.
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: 0.5)).tap()
        let viewport = app.descendants(matching: .any)["plotInspectorGraph"].firstMatch
        XCTAssertTrue(viewport.waitForExistence(timeout: 5))
        XCTAssertEqual(viewport.value as? String, "Center 0, 0")
        let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 55, dy: -36)))
        XCTAssertNotEqual(viewport.value as? String, "Center 0, 0")
        let range = app.staticTexts["plotRange"]
        func limit() throws -> Double {
            try XCTUnwrap(Double(range.label.replacingOccurrences(of: "Axis range ±", with: "")))
        }
        let beforePinch = try limit()
        viewport.pinch(withScale: 1.37, velocity: 1)
        let afterPinch = try limit()
        XCTAssertLessThan(afterPinch, beforePinch * 0.95)
        XCTAssertFalse([0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000].contains(afterPinch))
        viewport.pinch(withScale: 0.66, velocity: -1.4)
        XCTAssertGreaterThan(try limit(), afterPinch)
        let panned = try XCTUnwrap(viewport.value as? String)
        app.buttons["Zoom out"].tap()
        capture("Full graph on sketchbook paper", app: app)
        app.buttons["savePlotZoom"].tap()
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        XCTAssertNotEqual(graph.value as? String, onPageRange)
        XCTAssertEqual(graph.frame.origin.x, onPageFrame.origin.x, accuracy: 2)
        reopen(app)
        let expand = app.buttons["openPlotZoom"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        expand.tap()
        XCTAssertTrue(viewport.waitForExistence(timeout: 5))
        XCTAssertEqual(viewport.value as? String, panned)
        app.buttons["Center graph"].tap()
        XCTAssertEqual(viewport.value as? String, "Center 0, 0")
        app.buttons["Cancel"].tap()
        expand.tap()
        XCTAssertTrue(viewport.waitForExistence(timeout: 5))
        XCTAssertEqual(viewport.value as? String, panned)
        app.buttons["Cancel"].tap()

        app.buttons["Add page"].tap()
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.24))
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.83, dy: 0.82))
        high.press(forDuration: 0.05, thenDragTo: low, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 5))
        low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pen"].isSelected)
    }

    func testWritesAndPlotsARaisedQuadraticExponent() throws {
        let (app, paper) = try notebook()
        line(on: paper, 0.239, 0.315, 0.254, 0.347)
        line(on: paper, 0.254, 0.347, 0.278, 0.314)
        equals(on: paper, x: 0.299)
        line(on: paper, 0.350, 0.312, 0.399, 0.310)
        line(on: paper, 0.375, 0.312, 0.367, 0.349)
        line(on: paper, 0.407, 0.285, 0.419, 0.279)
        line(on: paper, 0.419, 0.279, 0.431, 0.286)
        line(on: paper, 0.431, 0.286, 0.407, 0.303)
        line(on: paper, 0.407, 0.303, 0.433, 0.302)

        let choices = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["plotHandwrittenMath", "insertHandwrittenMath"]))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 12))
        let plot = app.buttons["plotHandwrittenMath"]
        if plot.exists {
            plot.tap()
        } else {
            app.buttons["insertHandwrittenMath"].tap()
            let option = app.buttons.matching(NSPredicate(format: "label MATCHES[c] %@", "Use reading v *= *t\\^2")).firstMatch
            if option.exists { option.tap() }
            app.buttons["insertMathPlot"].tap()
        }
        XCTAssertTrue(waitForMath("Graph v = t^2", on: paper))
        app.buttons["openPlotZoom"].tap()
        let graph = app.descendants(matching: .any)["plotInspectorGraph"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        XCTAssertEqual(graph.label, "Graph of v = t²")
        capture("Handwritten quadratic in Swift Charts", app: app)
    }

    func testPlotsAnExponentFollowedByAnOperator() throws {
        let (app, paper) = try notebook()
        line(on: paper, 0.239, 0.315, 0.254, 0.347)
        line(on: paper, 0.254, 0.347, 0.278, 0.314)
        equals(on: paper, x: 0.299)
        line(on: paper, 0.350, 0.312, 0.399, 0.310)
        line(on: paper, 0.375, 0.312, 0.367, 0.349)
        line(on: paper, 0.407, 0.285, 0.419, 0.279)
        line(on: paper, 0.419, 0.279, 0.431, 0.286)
        line(on: paper, 0.431, 0.286, 0.407, 0.303)
        line(on: paper, 0.407, 0.303, 0.433, 0.302)

        line(on: paper, 0.449, 0.331, 0.469, 0.332)
        line(on: paper, 0.459, 0.322, 0.459, 0.341)
        line(on: paper, 0.487, 0.312, 0.517, 0.312)
        line(on: paper, 0.517, 0.312, 0.495, 0.351)

        let choices = app.buttons.matching(NSPredicate(format: "identifier IN %@", ["plotHandwrittenMath", "insertHandwrittenMath"]))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 12))
        let plot = app.buttons["plotHandwrittenMath"]
        if plot.exists {
            plot.tap()
        } else {
            app.buttons["insertHandwrittenMath"].tap()
            let option = app.buttons.matching(NSPredicate(format: "label MATCHES[c] %@", "Use reading v *= *t\\^2 *\\+ *7")).firstMatch
            if option.exists { option.tap() }
            app.buttons["insertMathPlot"].tap()
        }
        let expression = try XCTUnwrap(paper.value as? String)
        XCTAssertTrue(expression.replacingOccurrences(of: " ", with: "").contains("Graphv=t^2+7"), expression)
        app.buttons["openPlotZoom"].tap()
        let graph = app.descendants(matching: .any)["plotInspectorGraph"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 5))
        XCTAssertEqual(graph.label.replacingOccurrences(of: " ", with: ""), "Graphofv=t²+7")
        capture("Handwritten power followed by addition", app: app)
    }

    private func notebook() throws -> (XCUIApplication, XCUIElement) {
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
        return (app, paper)
    }

    private func reopen(_ app: XCUIApplication) {
        app.buttons["Notebooks"].tap()
        let notebook = app.descendants(matching: .any)["book-Math practice"].firstMatch
        XCTAssertTrue(notebook.waitForExistence(timeout: 6))
        notebook.tap()
    }

    private func lasso(on app: XCUIApplication, x: CGFloat, y: CGFloat) {
        app.buttons["Lasso"].tap()
        let surface = app.descendants(matching: .any)["lassoCanvas"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 5))
        surface.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    private func waitForMath(_ value: String, on paper: XCUIElement) -> Bool {
        let expected = NSPredicate(format: "value CONTAINS %@", value)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expected, object: paper)], timeout: 12) == .completed
    }

    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func line(on paper: XCUIElement, _ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        let start = paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        let end = paper.coordinate(withNormalizedOffset: CGVector(dx: x2, dy: y2))
        start.press(forDuration: 0.03, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    private func equals(on paper: XCUIElement, x: CGFloat) {
        line(on: paper, x, 0.327, x + 0.029, 0.327)
        line(on: paper, x + 0.001, 0.337, x + 0.029, 0.337)
    }
}
#endif
