#if os(iOS)
import UIKit
import XCTest
@testable import Folio

final class PencilShortcutTests: XCTestCase {
    func testEraserRestoresTheToolUsedBeforeIt() {
        XCTAssertEqual(PencilCommand(preference: .switchEraser, tool: .highlight, previous: .hand), .select(.erase))
        XCTAssertEqual(PencilCommand(preference: .switchEraser, tool: .erase, previous: .highlight), .select(.highlight))
        XCTAssertEqual(PencilCommand(preference: .switchEraser, tool: .erase, previous: nil), .select(.pen))
    }

    func testPreviousToolRequiresARealSelection() {
        XCTAssertEqual(PencilCommand(preference: .switchPrevious, tool: .pen, previous: nil), .none)
        XCTAssertEqual(PencilCommand(preference: .switchPrevious, tool: .pen, previous: .text), .select(.text))
    }

    func testAppAndSystemPalettePreferences() {
        XCTAssertEqual(PencilCommand(preference: .showColorPalette, tool: .pen, previous: nil), .palette(.colors))
        XCTAssertEqual(PencilCommand(preference: .showInkAttributes, tool: .pen, previous: nil), .palette(.attributes))
        XCTAssertEqual(PencilCommand(preference: .ignore, tool: .pen, previous: nil), .none)
        if #available(iOS 17.5, *) {
            XCTAssertEqual(PencilCommand(preference: .showContextualPalette, tool: .pen, previous: nil), .palette(.tools))
            XCTAssertEqual(PencilCommand(preference: .runSystemShortcut, tool: .pen, previous: nil), .none)
        }
    }
}
#endif
