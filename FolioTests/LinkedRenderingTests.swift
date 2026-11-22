import PDFKit
import XCTest
@testable import Folio

final class LinkedRenderingTests: XCTestCase {
    @MainActor
    func testSavePreservesOriginalLinkAndPageRotationAndReplacesLocalMarks() async throws {
        var book = Book(title: "Plan", cover: .fern, pages: [Leaf(text: "Original")])
        let doc = try XCTUnwrap(PDFDocument(data: PDFExchange.render(book, source: nil).data))
        let sourcePage = try XCTUnwrap(doc.page(at: 0))
        sourcePage.rotation = 90
        let hyperlink = PDFAnnotation(bounds: CGRect(x: 10, y: 20, width: 60, height: 20), forType: .link, withProperties: nil)
        hyperlink.url = URL(string: "https://example.com/plan")
        sourcePage.addAnnotation(hyperlink)
        let bytes = try XCTUnwrap(doc.dataRepresentation())
        let original = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try bytes.write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }
        book = try PDFExchange.decode(bytes, title: "Plan").book
        book.pages[0].ink = [Mark(points: [.init(x: 25, y: 50), .init(x: 80, y: 55)], pigment: .brick, width: 3, highlighted: false)]
        book.pages[0].text = "Review"
        book.pages.append(Leaf(text: "Extra page"))
        let first = try await LinkedPDFRendering.render(book, original: original)
        let checked = try XCTUnwrap(PDFDocument(data: first))
        XCTAssertEqual(checked.pageCount, 2)
        let page = try XCTUnwrap(checked.page(at: 0))
        XCTAssertEqual(page.rotation, 90)
        XCTAssertTrue(page.string?.contains("Original") == true)
        XCTAssertTrue(page.annotations.contains { $0.url == hyperlink.url && $0.type == "Link" })
        XCTAssertTrue(page.annotations.contains { $0.contents == "Review" })
        XCTAssertEqual(page.annotations.filter { $0.type == "Ink" }.count, 1)
        XCTAssertTrue(checked.page(at: 1)?.string?.contains("Extra page") == true)
        book.pages[0].ink = nil
        let second = try await LinkedPDFRendering.render(book, original: original)
        XCTAssertFalse(PDFDocument(data: second)!.page(at: 0)!.annotations.contains { $0.type == "Ink" })
        XCTAssertEqual(try Data(contentsOf: original), bytes)
    }
}
