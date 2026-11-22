import XCTest
#if os(iOS)
import UIKit
#endif

@MainActor
final class BrushFlow: XCTestCase {
    func testBrushChoicesAndLassoOnMidnightPaper() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        app.descendants(matching: .any)["shelf-paper"].firstMatch.activate()
        let dark = app.buttons["paper-midnight"]
        XCTAssertTrue(dark.waitForExistence(timeout: 10))
        dark.activate()
        let title = app.textFields["notebookTitle"]
        title.activate()
        title.enter("Ink study")
        app.buttons["Create"].activate()

        let options = app.buttons["brushOptions"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        app.buttons["Pen"].activate()
        let colorWell = app.descendants(matching: .any)["customInkPicker"].firstMatch
        XCTAssertTrue(colorWell.waitForExistence(timeout: 5))
        #if os(iOS)
        app.buttons["inkTip-monoline"].activate()
        #endif
        app.buttons["inkColor-cobalt"].activate()
        app.buttons["inkWidth-broad"].activate()
        app.buttons["doneInkOptions"].activate()
        XCTAssertTrue((options.value as? String)?.contains("Cobalt") == true)

        let canvas = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertEqual(canvas.value as? String, "Midnight dots paper")
        func position(_ x: CGFloat, _ y: CGFloat, on element: XCUIElement) -> XCUICoordinate {
            element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func stroke(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            let from = position(x1, y1, on: canvas), to = position(x2, y2, on: canvas)
            #if os(macOS)
            from.click(forDuration: 0.1, thenDragTo: to)
            #else
            from.press(forDuration: 0.05, thenDragTo: to)
            #endif
        }
        func assertCount(_ n: Int, file: StaticString = #filePath, line: UInt = #line) {
            let expected = "Drawing surface, \(n) \(n == 1 ? "stroke" : "strokes")"
            let predicate = NSPredicate(format: "label == %@", expected)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: canvas)], timeout: 7), .completed, file: file, line: line)
        }
        stroke(0.26, 0.30, 0.33, 0.18)
        stroke(0.33, 0.18, 0.40, 0.30)
        stroke(0.29, 0.25, 0.37, 0.25)
        assertCount(3)
        app.buttons["Highlight"].activate()
        options.activate()
        app.buttons["inkColor-rose"].activate()
        app.buttons["inkWidth-medium"].activate()
        app.buttons["doneInkOptions"].activate()
        XCTAssertTrue((options.value as? String)?.contains("Rose") == true)
        stroke(0.24, 0.34, 0.42, 0.34)
        assertCount(4)

        app.buttons["Lasso"].activate()
        let lasso = app.descendants(matching: .any)["lassoCanvas"].firstMatch
        let target = position(0.33, 0.34, on: lasso)
        #if os(macOS)
        target.click()
        #else
        target.tap()
        #endif
        let delete = app.buttons["Delete selected ink"]
        XCTAssertTrue(delete.waitForExistence(timeout: 6))
        delete.activate()
        app.buttons["Pen"].activate()
        assertCount(3)
        app.buttons["Undo"].activate()
        assertCount(4)
        options.activate()
        XCTAssertTrue(app.buttons["inkColor-cobalt"].isSelected)
        XCTAssertTrue(app.buttons["inkWidth-broad"].isSelected)
        #if os(iOS)
        XCTAssertTrue(app.buttons["inkTip-monoline"].isSelected)
        #endif
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Brush options on midnight paper"
        preview.lifetime = .keepAlways
        add(preview)
        app.buttons["doneInkOptions"].activate()
        let quickColor = app.buttons["quickInk-snow"]
        if quickColor.exists {
            quickColor.activate()
            app.buttons["quickWidth-fine"].activate()
            XCTAssertTrue((options.value as? String)?.contains("Snow") == true)
            XCTAssertTrue(app.buttons["quickWidth-fine"].isSelected)
        }
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad && app.frame.height > app.frame.width {
            app.buttons["quickInk-cobalt"].activate()
            app.buttons["quickWidth-broad"].activate()
            stroke(0.15, 0.59, 0.88, 0.59)
            assertCount(5)
            app.buttons["Notebooks"].activate()
            app.descendants(matching: .any)["shelf-library"].firstMatch.activate()
            let notebook = app.descendants(matching: .any)["book-Ink study"].firstMatch
            XCTAssertTrue(notebook.waitForExistence(timeout: 5))
            notebook.activate()
            XCTAssertTrue(canvas.waitForExistence(timeout: 8))
            assertCount(5)
            try assertContinuousCobaltLine(in: canvas.frame, app: app)
        }
        #endif
    }

    #if os(iOS)
    // Count inked columns in a thin strip across a restored stroke. A missing
    // drawing tile leaves a wide gap even when the saved stroke count is correct.
    private func assertContinuousCobaltLine(in page: CGRect, app: XCUIApplication) throws {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let strip = CGRect(x: page.minX + 0.20 * page.width - app.frame.minX,
                           y: page.minY + 0.59 * page.height - app.frame.minY - 8,
                           width: 0.63 * page.width, height: 16)
        let crop = try XCTUnwrap(image.cropping(to: strip.applying(CGAffineTransform(scaleX: scale, y: scale)).integral))
        let width = crop.width, height = crop.height
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        var inkedColumns = 0
        for x in 0..<width {
            if (0..<height).contains(where: { y in
                let offset = (y * width + x) * 4
                let blue = Int(pixels[offset + 2])
                return blue > 120 && blue > Int(pixels[offset]) + 65 && blue > Int(pixels[offset + 1]) + 35
            }) { inkedColumns += 1 }
        }
        XCTAssertGreaterThan(Double(inkedColumns) / Double(width), 0.97,
                             "Reopened handwriting should remain continuous across the page.")
    }
    #endif
}
