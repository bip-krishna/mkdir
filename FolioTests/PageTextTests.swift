import PDFKit
import XCTest
@testable import Folio

final class PageTextTests: XCTestCase {
    func testHitTestingAndPersistenceKeepLegacyAndPositionedText() throws {
        var page = Leaf(text: "Legacy paragraph")
        let legacy = page.textTarget(at: CGPoint(x: 43, y: 43))
        XCTAssertEqual(legacy.id, page.id)
        var label = page.textTarget(at: CGPoint(x: 230, y: 214))
        XCTAssertNotEqual(label.id, legacy.id)
        label.text = "Margin note"
        page.setText(label)
        let reopened = try JSONDecoder().decode(Leaf.self, from: JSONEncoder().encode(page))
        XCTAssertEqual(reopened.textTarget(at: CGPoint(x: 231, y: 216)), label)
        XCTAssertEqual(reopened.text, "Legacy paragraph")
        label.text = ""
        page.setText(label)
        XCTAssertEqual(page.allText, [legacy])
    }

    @MainActor
    func testExportAndLinkedWritePlaceTwoTextBlocksAtTheirPageCoordinates() async throws {
        let blocks = [PageText(origin: CGPoint(x: 42, y: 85), text: "Oak"),
                      PageText(origin: CGPoint(x: 285, y: 382), text: "Willow")]
        var book = Book(title: "Positions", cover: .fern, pages: [Leaf()])
        let original = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try PDFExchange.render(book, source: nil).data.write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }
        book.pages[0].textBlocks = blocks
        let exported = try XCTUnwrap(PDFDocument(data: PDFExchange.render(book, source: nil).data))
        let page = try XCTUnwrap(exported.page(at: 0))
        for block in blocks {
            let selection = try XCTUnwrap(exported.findString(block.text, withOptions: []).first)
            XCTAssertEqual(selection.bounds(for: page).minX, block.origin.x, accuracy: 2)
            XCTAssertEqual(selection.bounds(for: page).maxY, page.bounds(for: .mediaBox).height - block.origin.y, accuracy: 6)
        }
        book.pages[0].pdfPage = 1
        let bytes = try await LinkedPDFRendering.render(book, original: original)
        let linked = try XCTUnwrap(PDFDocument(data: bytes)?.page(at: 0))
        for block in blocks {
            let note = try XCTUnwrap(linked.annotations.first { $0.contents == block.text })
            XCTAssertEqual(note.bounds.minX, block.origin.x, accuracy: 1)
            XCTAssertEqual(note.bounds.maxY, 792 - block.origin.y, accuracy: 1)
            XCTAssertLessThan(note.bounds.width, 100, "Short labels should only occupy their own part of the line.")
        }
    }
}
