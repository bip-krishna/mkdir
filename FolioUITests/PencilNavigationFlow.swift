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

    func testPinchesThePageAndWritesOnTwoDimensionalCanvas() throws {
        let app = try notebook()
        let paper = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let originalWidth = paper.frame.width
        app.buttons["Hand"].tap()
        let area = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.51))
        app.windows.firstMatch.pinch(withScale: 1.6, velocity: 1)
        app.buttons["Pen"].tap()
        XCTAssertGreaterThan(paper.frame.width, originalWidth * 1.2)
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Fit width"].firstMatch.tap()

        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Free canvas"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Free canvas"].waitForExistence(timeout: 5))
        app.buttons["Hand"].tap()
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.72))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.72))
        right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .fast, thenHoldForDuration: 0)
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.84))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.23))
        low.press(forDuration: 0.05, thenDragTo: high, withVelocity: .fast, thenHoldForDuration: 0)
        app.buttons["Pen"].tap()
        let first = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        XCTAssertFalse(first.isHittable)
        area.press(forDuration: 0.06, thenDragTo: area.withOffset(CGVector(dx: 38, dy: 16)))
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.isEnabled)
        let savedTile = app.descendants(matching: .any)["pageCanvas-2"].firstMatch
        XCTAssertEqual(savedTile.label, "Drawing surface, 1 stroke")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Free canvas with handwriting"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Notebooks"].tap()
        app.descendants(matching: .any)["book-pencil studies"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Free canvas"].waitForExistence(timeout: 5))
        app.buttons["Page 2"].tap()
        XCTAssertTrue(savedTile.waitForExistence(timeout: 5))
        XCTAssertEqual(savedTile.label, "Drawing surface, 1 stroke")
    }

    func testFreeCanvasPinchKeepsTheVisibleAreaInPlace() throws {
        let app = try notebook()
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Free canvas"].firstMatch.tap()
        let tile = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        app.buttons["brushOptions"].tap()
        app.buttons["inkColor-cobalt"].tap()
        app.buttons["inkWidth-broad"].tap()
        app.buttons["doneInkOptions"].tap()
        let strokeStart = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.47))
        let strokeEnd = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.53))
        strokeStart.press(forDuration: 0.06, thenDragTo: strokeEnd)
        XCTAssertEqual(tile.label, "Drawing surface, 1 stroke")
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Write with Apple Pencil"].firstMatch.tap()
        try assertCobaltInkVisible(in: app, "before pinching")

        let scroll = app.scrollViews.firstMatch
        let focus = CGPoint(x: tile.frame.midX, y: tile.frame.midY)
        func location(on frame: CGRect) -> CGPoint {
            CGPoint(x: (focus.x - frame.minX) / frame.width,
                    y: (focus.y - frame.minY) / frame.height)
        }

        let start = tile.frame
        let anchor = location(on: start)
        XCTAssertTrue(scroll.exists)
        tile.pinch(withScale: 1.67, velocity: 1.5)
        let closer = tile.frame
        XCTAssertGreaterThan(closer.width, start.width * 1.15)
        XCTAssertEqual(location(on: closer).x, anchor.x, accuracy: 0.09)
        XCTAssertEqual(location(on: closer).y, anchor.y, accuracy: 0.09)
        try assertCobaltInkVisible(in: app, "after zooming in")
        tile.pinch(withScale: 0.68, velocity: -1.3)
        XCTAssertLessThan(tile.frame.width, closer.width * 0.96)
        XCTAssertEqual(location(on: tile.frame).x, anchor.x, accuracy: 0.09)
        XCTAssertEqual(location(on: tile.frame).y, anchor.y, accuracy: 0.09)
        try assertCobaltInkVisible(in: app, "after zooming out")
        XCTAssertEqual(tile.label, "Drawing surface, 1 stroke")
        XCTAssertTrue(app.buttons["Pen"].isSelected)
    }

    func testOneStrokeCrossesTheFreeCanvasSeamAndUndoesTogether() throws {
        let app = try notebook()
        app.buttons["Page settings"].tap()
        app.descendants(matching: .any)["Free canvas"].firstMatch.tap()
        let first = app.descendants(matching: .any)["pageCanvas-1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        app.buttons["brushOptions"].tap()
        app.buttons["inkColor-cobalt"].tap()
        app.buttons["inkWidth-broad"].tap()
        app.buttons["doneInkOptions"].tap()
        app.buttons["Hand"].tap()
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.58))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: 0.58))
        right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .slow, thenHoldForDuration: 0.1)
        app.buttons["Pen"].tap()

        let window = app.windows.firstMatch.frame
        let seam = (first.frame.maxX - window.minX) / window.width
        XCTAssertGreaterThan(seam, 0.29)
        XCTAssertLessThan(seam, 0.82)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: seam - 0.10, dy: 0.57))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: seam + 0.10, dy: 0.57))
        start.press(forDuration: 0.05, thenDragTo: end)
        let second = app.descendants(matching: .any)["pageCanvas-2"].firstMatch
        XCTAssertEqual(first.label, "Drawing surface, 1 stroke")
        XCTAssertEqual(second.label, "Drawing surface, 1 stroke")
        try assertCobaltInkVisible(in: app, "on the left of the seam",
                                   region: CGRect(x: seam - 0.08, y: 0.54, width: 0.06, height: 0.06))
        try assertCobaltInkVisible(in: app, "on the right of the seam",
                                   region: CGRect(x: seam + 0.02, y: 0.54, width: 0.06, height: 0.06))
        app.buttons["Undo"].tap()
        XCTAssertEqual(first.label, "Drawing surface, 0 strokes")
        XCTAssertEqual(second.label, "Drawing surface, 0 strokes")
        app.buttons["Redo"].tap()
        XCTAssertEqual(first.label, "Drawing surface, 1 stroke")
        XCTAssertEqual(second.label, "Drawing surface, 1 stroke")
        app.buttons["Erase"].tap()
        let wipeStart = app.coordinate(withNormalizedOffset: CGVector(dx: seam + 0.06, dy: 0.53))
        let wipeEnd = app.coordinate(withNormalizedOffset: CGVector(dx: seam + 0.06, dy: 0.61))
        wipeStart.press(forDuration: 0.05, thenDragTo: wipeEnd)
        app.buttons["Pen"].tap()
        XCTAssertEqual(first.label, "Drawing surface, 0 strokes")
        XCTAssertEqual(second.label, "Drawing surface, 0 strokes")
        app.buttons["Undo"].tap()
        app.buttons["Notebooks"].tap()
        app.descendants(matching: .any)["book-pencil studies"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Free canvas"].waitForExistence(timeout: 5))
        app.buttons["Page 2"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertEqual(second.label, "Drawing surface, 1 stroke")
    }

    private func assertCobaltInkVisible(in app: XCUIApplication, _ phase: String,
                                       region: CGRect = CGRect(x: 0.27, y: 0.29, width: 0.63, height: 0.44)) throws {
        let shot = app.screenshot()
        let image = try XCTUnwrap(shot.image.cgImage)
        // Sample the paper around the stroke, clear of the toolbar and notebook rail.
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let pixelsRegion = CGRect(x: width * region.minX, y: height * region.minY,
                                  width: width * region.width, height: height * region.height)
        let crop = try XCTUnwrap(image.cropping(to: pixelsRegion.integral))
        let side = 128
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                              bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let containsInk = stride(from: 0, to: side * side * 4, by: 4).contains { offset in
            let blue = Int(pixels[offset + 2])
            return blue > 130 && blue - Int(pixels[offset]) > 70 && blue - Int(pixels[offset + 1]) > 42
        }
        if !containsInk {
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = "Missing visible ink " + phase
            add(attachment)
        }
        XCTAssertTrue(containsInk, "The cobalt stroke should be visible " + phase)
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
