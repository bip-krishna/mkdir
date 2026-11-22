import XCTest

@MainActor
final class CloudFilesFlow: XCTestCase {
    func testGoogleDriveIsAvailableFromCloudFiles() {
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        let tab = app.descendants(matching: .any)["shelf-cloud"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.activate()
        XCTAssertTrue(app.staticTexts["Google Drive"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["driveNeedsConfiguration"].exists ||
                      app.buttons["connectGoogleDrive"].exists)
        if app.buttons["connectGoogleDrive"].exists {
            XCTAssertFalse(app.staticTexts["driveProblem"].exists)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = "Google Drive in Cloud Files"
            capture.lifetime = .keepAlways
            add(capture)
        }
    }

    #if os(iOS)
    func testNotebookSyncIsOptIn() throws {
        let app = XCUIApplication()
        app.launchEnvironment["FOLIO_TEST_LIBRARY"] = UUID().uuidString
        app.launchNotebookWindow()
        let create = app.buttons["newNotebook"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let title = app.textFields["notebookTitle"]
        title.tap()
        title.typeText("Field notes")
        app.buttons["Create"].tap()
        XCTAssertTrue(app.buttons["Pen"].waitForExistence(timeout: 8))
        let cloud = app.descendants(matching: .any)["notebookDriveSync"].firstMatch
        try XCTSkipUnless(cloud.exists, "A Google OAuth client is needed to show the notebook sync menu.")
        cloud.tap()
        XCTAssertTrue(app.descendants(matching: .any)["Sync with Google Drive"].firstMatch.waitForExistence(timeout: 5))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Enable notebook sync"
        capture.lifetime = .keepAlways
        add(capture)
    }
    #endif
}
