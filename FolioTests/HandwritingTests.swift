import PDFKit
import XCTest
@testable import Folio

final class HandwritingTests: XCTestCase {
    private func stroke(_ samples: [InkSample], scale: CGFloat = 1, highlighted: Bool = false) -> Mark {
        var mark = Mark(points: [], pigment: .ocean, width: 4, highlighted: highlighted)
        mark.append(samples, scale: scale)
        return mark
    }

    private var increasingPressure: [InkSample] {
        [0.01, 0.05, 0.2, 0.65, 0.95].enumerated().map { i, pressure in
            InkSample(location: CGPoint(x: 20 + 10 * i, y: 50), pressure: pressure)
        }
    }

    func testConfirmedStrokePreservesPressureZoomAndRemainsIndependentOfPredictions() throws {
        let confirmed = stroke(increasingPressure, scale: 0.5)
        var preview = confirmed
        let prediction = InkSample(location: CGPoint(x: 80, y: 70), pressure: 0.1)
        preview.append([prediction.scaled(by: 0.5)], scale: 1)
        XCTAssertEqual(confirmed.points.last, CGPoint(x: 30, y: 25))
        XCTAssertEqual(preview.points.last, CGPoint(x: 40, y: 35))
        XCTAssertEqual(confirmed.pressures, increasingPressure.compactMap(\.pressure))
        let persisted = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(confirmed))
        XCTAssertEqual(persisted.points, confirmed.points)
        XCTAssertEqual(persisted.pressures, confirmed.pressures)
        let widths = persisted.inkRuns.map(\.width)
        XCTAssertLessThan(try XCTUnwrap(widths.first), try XCTUnwrap(widths.last))
        XCTAssertTrue(widths.elementsEqual(widths.sorted()))
    }

    func testRoundingPreservesEndsAndHighlighterMaintainsUniformCoverage() throws {
        let samples = [
            InkSample(location: CGPoint(x: 0, y: 40), pressure: 0),
            InkSample(location: .zero, pressure: 1),
            InkSample(location: CGPoint(x: 40, y: 0), pressure: 0.1)
        ]
        let mark = stroke(samples, highlighted: true)
        let run = try XCTUnwrap(mark.inkRuns.first)
        XCTAssertEqual(mark.inkRuns.count, 1)
        XCTAssertEqual(run.width, mark.width)
        XCTAssertEqual(run.points.first, samples.first?.location)
        XCTAssertEqual(run.points.last, samples.last?.location)
        XCTAssertGreaterThan(run.points.count, samples.count)
        XCTAssertFalse(run.points.contains(.zero))
        XCTAssertTrue(mark.hits(.zero))
    }

    func testNeutralFingerOrMouseDotAndLegacyPolyline() throws {
        let point = CGPoint(x: 12, y: 14)
        let dot = stroke([InkSample(location: point), InkSample(location: point)])
        let run = try XCTUnwrap(dot.inkRuns.first)
        XCTAssertEqual(run.points, [point])
        XCTAssertEqual(run.width, dot.width)
        let pencilDot = stroke([0.0, 0.8, 0.0].map { InkSample(location: point, pressure: $0) })
        XCTAssertEqual(pencilDot.points.count, 1)
        XCTAssertEqual(pencilDot.pressures, [0.8])
        let json = #"{"id":"731B66BD-E934-496B-9D3B-A2B0F59F5753","points":[[0,0],[10,20],[40,0]],"pigment":"graphite","width":3,"highlighted":false}"#
        let old = try JSONDecoder().decode(Mark.self, from: Data(json.utf8))
        let oldRun = try XCTUnwrap(old.inkRuns.first)
        XCTAssertNil(old.pressures)
        XCTAssertEqual(oldRun.width, 3)
        XCTAssertEqual(oldRun.points, old.points)
    }

    @MainActor
    func testLinkedPDFRoundTripRetainsPressureWidthsAndOneUniformHighlighter() async throws {
        var book = Book(title: "Handwriting", cover: .fern, pages: [Leaf()])
        let original = try PDFExchange.render(book, source: nil).data
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try original.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        book = try PDFExchange.decode(original, title: "Handwriting").book
        let pen = stroke(increasingPressure)
        let highlight = stroke(increasingPressure.map {
            InkSample(location: CGPoint(x: $0.location.x, y: $0.location.y + 40), pressure: $0.pressure)
        }, highlighted: true)
        book.pages[0].ink = [pen, highlight]
        let result = try await LinkedPDFRendering.render(book, original: file)
        let page = try XCTUnwrap(PDFDocument(data: result)?.page(at: 0))
        let ink = page.annotations.filter { $0.type == "Ink" }
        let widths = ink.compactMap { $0.border?.lineWidth }.sorted()
        let expected = (Array(Set(pen.inkRuns.map(\.width))) + [highlight.width]).sorted()
        XCTAssertEqual(widths.count, expected.count)
        for (actual, target) in zip(widths, expected) { XCTAssertEqual(actual, target, accuracy: 0.01) }

        // PDFKit returns annotation-local paths. Recover the actual start and
        // end positions on the reopened page, including Folio's flipped y-axis.
        let paths = ink.flatMap { annotation in
            (annotation.paths ?? []).map {
                (annotation.border?.lineWidth ?? 0,
                 $0.bounds.offsetBy(dx: annotation.bounds.minX, dy: annotation.bounds.minY))
            }
        }
        let geometry = pen.inkRuns + highlight.inkRuns
        XCTAssertEqual(paths.count, geometry.count)
        let pageHeight = page.bounds(for: .cropBox).height
        for run in geometry {
            let start = try XCTUnwrap(run.points.first)
            let end = try XCTUnwrap(run.points.last)
            XCTAssertTrue(paths.contains { width, bounds in
                abs(width - run.width) < 0.01 &&
                abs(bounds.minX - start.x) < 0.01 && abs(bounds.maxX - end.x) < 0.01 &&
                abs(bounds.minY - (pageHeight - start.y)) < 0.01 && abs(bounds.maxY - (pageHeight - end.y)) < 0.01
            }, "Missing on-page path with width \(run.width) from \(start) to \(end)")
        }
    }
}
