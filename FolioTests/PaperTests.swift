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
}
