import XCTest

final class NotebookFlow: XCTestCase {
    @MainActor
    func testWriteDrawAndReopenNotebook() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        let newButton = app.buttons["newNotebook"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 12))
        newButton.activate()
        let title = app.textFields["notebookTitle"]
        title.activate()
        title.enter("field studies")
        app.buttons["Create"].activate()
        let pageText = app.buttons["Text"]
        XCTAssertTrue(pageText.waitForExistence(timeout: 8))
        for name in ["Hand", "Pen", "Highlight", "Erase", "Text"] {
            XCTAssertTrue(app.buttons[name].isHittable, "The floating toolbar should expose \(name).")
        }
        app.buttons["Highlight"].activate()
        XCTAssertTrue(app.buttons["Highlight"].isSelected)
        app.buttons["Erase"].activate()
        XCTAssertTrue(app.buttons["Erase"].isSelected)
        pageText.activate()
        app.placeText(x: 0.20, y: 0.10)
        let editor = app.textViews["inlineText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.enter("oak leaves")
        app.buttons["finishTyping"].activate()
        app.placeText(x: 0.55, y: 0.20)
        editor.enter("willow")
        app.buttons["finishTyping"].activate()
        app.buttons["Pen"].activate()
        let page = app.descendants(matching: .any)["pageCanvas"].firstMatch
        XCTAssertTrue(page.exists)
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.3))
        let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.4))
        #if os(macOS)
        start.click(forDuration: 0.2, thenDragTo: end)
        #else
        start.press(forDuration: 0.1, thenDragTo: end)
        #endif
        XCTAssertEqual(page.label, "Drawing surface, 1 stroke")
        app.buttons["Undo"].activate()
        XCTAssertEqual(page.label, "Drawing surface, 0 strokes")
        XCTAssertTrue(app.buttons["Redo"].isEnabled)
        app.buttons["Redo"].activate()
        app.buttons["Add page"].activate()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].exists)
        app.buttons["Previous page"].activate()
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Notebook editor"
        attachment.lifetime = .keepAlways
        add(attachment)
        // Backgrounding flushes the journal before terminating it.
        #if os(iOS)
        XCUIDevice.shared.press(.home)
        #endif
        app.terminate()
        app.launchNotebookWindow()
        let book = app.descendants(matching: .any)["book-field studies"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.activate()
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 8))
        XCTAssertEqual(page.label, "Drawing surface, 1 stroke")
        pageText.activate()
        app.placeText(x: 0.20, y: 0.10)
        XCTAssertEqual(editor.value as? String, "oak leaves")
        app.buttons["finishTyping"].activate()
        app.placeText(x: 0.55, y: 0.20)
        XCTAssertEqual(editor.value as? String, "willow")
        let typing = XCTAttachment(screenshot: app.screenshot())
        typing.name = "Typing directly on the page"
        typing.lifetime = .keepAlways
        add(typing)
    }
}
extension XCUIElement {
    @MainActor func enter(_ text: String) {
        #if os(macOS)
        for letter in text { typeKey(String(letter), modifierFlags: []) }
        #else
        typeText(text)
        #endif
    }

    @MainActor func activate() {
        #if os(macOS)
        click()
        #else
        tap()
        #endif
    }
}

extension XCUIApplication {
    @MainActor func launchNotebookWindow() {
        launch()
        #if os(macOS)
        // AppKit can restore a running app with all of its windows closed.
        let window = windows.firstMatch
        if !window.waitForExistence(timeout: 3) {
            typeKey("n", modifierFlags: .command)
            XCTAssertTrue(window.waitForExistence(timeout: 8), "Folio should open a notebook window with Command-N.")
        }
        #endif
    }

    @MainActor func placeText(x: CGFloat, y: CGFloat) {
        let surface = descendants(matching: .any)["textCanvas"].firstMatch
        XCTAssertTrue(surface.waitForExistence(timeout: 5))
        let point = surface.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        #if os(macOS)
        point.click()
        #else
        point.tap()
        #endif
    }
}
