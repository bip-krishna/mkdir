import XCTest
@testable import Folio

final class InkLassoTests: XCTestCase {
    private func line(_ from: CGPoint, _ to: CGPoint) -> Mark {
        Mark(points: [from, to], pigment: .moss, width: 2, highlighted: false)
    }

    func testLoopFindsCrossingStrokeAndTapPicksFrontmostMark() {
        let across = line(CGPoint(x: 0, y: 15), CGPoint(x: 80, y: 15))
        let above = line(CGPoint(x: 12, y: 2), CGPoint(x: 30, y: 2))
        let overlapping = line(CGPoint(x: 12, y: 15), CGPoint(x: 20, y: 15))
        let marks = [across, above, overlapping]
        let loop = [CGPoint(x: 10, y: 10), CGPoint(x: 25, y: 10),
                    CGPoint(x: 25, y: 25), CGPoint(x: 10, y: 25)]
        XCTAssertEqual(InkSelection.enclosed(marks, by: loop, tapRadius: 2), [across.id, overlapping.id])
        XCTAssertEqual(InkSelection.enclosed(marks, by: [CGPoint(x: 14, y: 15)], tapRadius: 2), [overlapping.id])
    }

    func testMovementKeepsEntireStrokeOnThePage() {
        let mark = line(CGPoint(x: 15, y: 20), CGPoint(x: 25, y: 40))
        let bounds = InkSelection.bounds(of: [mark])
        let offset = InkSelection.translation(CGSize(width: -100, height: 120), for: bounds,
                                              in: CGSize(width: 100, height: 100))
        let moved = mark.translated(by: offset)
        XCTAssertEqual(moved.id, mark.id)
        XCTAssertEqual(InkSelection.bounds(of: [moved]).minX, 0)
        XCTAssertEqual(InkSelection.bounds(of: [moved]).maxY, 100)
    }
}
