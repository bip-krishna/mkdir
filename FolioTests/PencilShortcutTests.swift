#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import Folio

final class PencilShortcutTests: XCTestCase {
    func testToolRingFollowsHoverAndStaysInsideSplitView() {
        let size = CGSize(width: 340, height: 500)
        let diameter: CGFloat = 210
        XCTAssertEqual(PencilToolWheel.center(for: .center, in: size, diameter: diameter),
                       CGPoint(x: 170, y: 250))
        XCTAssertEqual(PencilToolWheel.center(for: UnitPoint(x: 0.5, y: 0.6), in: size, diameter: diameter),
                       CGPoint(x: 170, y: 300))
        for anchor in [UnitPoint.topLeading, .topTrailing, .bottomLeading, .bottomTrailing] {
            let center = PencilToolWheel.center(for: anchor, in: size, diameter: diameter)
            let ring = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
            XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4).contains(ring))
        }
    }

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
