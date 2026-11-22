import XCTest
import CoreGraphics
#if os(macOS)
import PDFKit
#endif

@MainActor
final class PDFSyncFlow: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        return app
    }

    func testChooseLinkedPDFOrCopy() {
        let app = launch()
        let menu = app.descendants(matching: .any)["openPDF"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        #if os(macOS)
        menu.click()
        XCTAssertTrue(app.menuItems["Link PDF for auto-save…"].exists)
        XCTAssertTrue(app.menuItems["Import a copy…"].exists)
        app.typeKey(.escape, modifierFlags: [])
        #else
        menu.tap()
        XCTAssertTrue(app.buttons["Link PDF for auto-save…"].exists)
        XCTAssertTrue(app.buttons["Import a copy…"].exists)
        app.buttons["Link PDF for auto-save…"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Cancel"].firstMatch.waitForExistence(timeout: 40))
        #endif
    }

    #if os(macOS)
    func testLinkedEditSavesThroughSystemPicker() throws {
        continueAfterFailure = false
        let file = URL.temporaryDirectory.appending(path: "Folio-UI-" + UUID().uuidString + ".pdf")
        var box = CGRect(x: 0, y: 0, width: 300, height: 500)
        let pdf = try XCTUnwrap(CGContext(file as CFURL, mediaBox: &box, nil))
        pdf.beginPDFPage(nil)
        pdf.endPDFPage()
        pdf.closePDF()
        defer { try? FileManager.default.removeItem(at: file) }
        let app = launch()
        app.descendants(matching: .any)["openPDF"].firstMatch.click()
        app.menuItems["Link PDF for auto-save…"].click()
        let panel = app.sheets["open-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        app.typeKey("g", modifierFlags: [.command, .shift])
        let path = panel.textFields["PathTextField"]
        XCTAssertTrue(path.waitForExistence(timeout: 5))
        path.typeKey("a", modifierFlags: .command)
        path.enter(file.path)
        XCTAssertEqual(path.value as? String, file.path)
        path.typeKey(.return, modifierFlags: [])
        let open = panel.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3), open.isEnabled { open.click() }
        let edit = app.buttons["Text"]
        XCTAssertTrue(edit.waitForExistence(timeout: 12))
        edit.click()
        app.placeText(x: 0.25, y: 0.13)
        let editor = app.textViews["inlineText"]
        editor.enter("reviewed")
        XCTAssertTrue(app.staticTexts["Saved to linked PDF"].waitForExistence(timeout: 12))
        let written = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertEqual(written.page(at: 0)?.annotations.compactMap(\.contents), ["reviewed"])
    }
    #endif
}
