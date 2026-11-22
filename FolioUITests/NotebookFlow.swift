import XCTest

final class NotebookFlow: XCTestCase {
    @MainActor
    func testWriteDrawAndReopenNotebook() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launch()
        let newButton = app.buttons["newNotebook"]
        XCTAssertTrue(newButton.waitForExistence(timeout: 12))
        newButton.activate()
        let title = app.textFields["notebookTitle"]
        title.activate()
        title.enter("field studies")
        app.buttons["Create"].activate()
        let pageText = app.buttons["Edit page text"]
        XCTAssertTrue(pageText.waitForExistence(timeout: 8))
        pageText.activate()
        let editor = app.textViews.firstMatch
        editor.activate()
        editor.enter("oak leaves")
        app.buttons["Done"].activate()
        // The pen is selected when a notebook opens. Drag across the page.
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
        app.launch()
        let book = app.descendants(matching: .any)["book-field studies"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 10))
        book.activate()
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 8))
        XCTAssertEqual(page.label, "Drawing surface, 1 stroke")
        pageText.activate()
        XCTAssertEqual(editor.value as? String, "oak leaves")
    }
}
private extension XCUIElement {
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
