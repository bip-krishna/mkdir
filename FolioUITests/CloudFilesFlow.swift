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
}
