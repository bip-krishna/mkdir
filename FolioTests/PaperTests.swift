import XCTest
@testable import Folio

final class PaperTests: XCTestCase {
    func testEraserHitsMiddleOfLongStroke() {
        let mark = Mark(points: [.zero, CGPoint(x: 100, y: 100)], pigment: .ocean, width: 3, highlighted: false)
        XCTAssertTrue(mark.hits(CGPoint(x: 50, y: 49)))
        XCTAssertFalse(mark.hits(CGPoint(x: 70, y: 30)))
    }
    func testPageTextCapacity() {
        let size = Leaf().size
        XCTAssertTrue(Paper.fits("A short line.", size: size))
        XCTAssertFalse(Paper.fits(String(repeating: "Many lines of text. ", count: 1200), size: size))
    }
    func testLegacyPageLoadsWithoutInk() throws {
        let json = #"{"id":"731B66BD-E934-496B-9D3B-A2B0F59F5753","text":"Earlier note","stock":"ruled"}"#
        let page = try JSONDecoder().decode(Leaf.self, from: Data(json.utf8))
        XCTAssertEqual(page.text, "Earlier note")
        XCTAssertNil(page.ink)
    }

    func testMidnightPaperKeepsTextLegibleAndPDFPagesUseDarkText() throws {
        let page = Leaf(stock: .midnight, text: "Night notes")
        let restored = try JSONDecoder().decode(Leaf.self, from: JSONEncoder().encode(page))
        XCTAssertEqual(restored.stock, .midnight)
        let gray = try XCTUnwrap(CGColorSpace(name: CGColorSpace.linearGray))
        func luminance(_ page: Leaf) throws -> CGFloat {
            try XCTUnwrap(page.textInk.converted(to: gray, intent: .defaultIntent, options: nil)?.components?.first)
        }
        XCTAssertGreaterThan(try luminance(restored), 0.8)
        XCTAssertLessThan(try luminance(Leaf(stock: .midnight, pdfPage: 1)), 0.2)
    }
}
