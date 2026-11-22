import PDFKit
import XCTest
@testable import Folio

final class PDFTests: XCTestCase {
    func testImportAndExportKeepOriginalPageContentAndNotes() throws {
        let original = Book(title: "Source", cover: .fern, pages: [Leaf(text: "Source drawing"), Leaf(stock: .grid)])
        let originalFile = try PDFExchange.render(original, source: nil)
        let imported = try PDFExchange.decode(originalFile.data, title: "Markup")
        XCTAssertEqual(imported.book.pages.map(\.pdfPage), [1, 2])
        let provider = try XCTUnwrap(CGDataProvider(data: imported.data as CFData))
        var marked = imported.book
        marked.pages[1].text = "Review notes"
        marked.pages[1].ink = [Mark(points: [CGPoint(x: 80, y: 20), CGPoint(x: 120, y: 20)], pigment: .brick, width: 4, highlighted: false)]
        let exported = try PDFExchange.render(marked, source: CGPDFDocument(provider))
        let reopened = try XCTUnwrap(PDFDocument(data: exported.data))
        XCTAssertEqual(reopened.pageCount, 2)
        XCTAssertTrue(reopened.page(at: 0)?.string?.contains("Source drawing") == true)
        XCTAssertTrue(reopened.page(at: 1)?.string?.contains("Review notes") == true)
        XCTAssertEqual(reopened.page(at: 1)?.bounds(for: .mediaBox).size, marked.pages[1].size)
        XCTAssertThrowsError(try PDFExchange.render(marked, source: nil))
    }

    func testInvalidPDFIsRejected() {
        XCTAssertThrowsError(try PDFExchange.decode(Data("hello".utf8), title: "broken"))
    }

    @MainActor
    func testImportedBackgroundSurvivesReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let book = Book(title: "Plan", cover: .clay, pages: [Leaf(stock: .plain)])
        let file = try PDFExchange.render(book, source: nil)
        let imported = try PDFExchange.decode(file.data, title: "Plan")
        try Library(directory: directory).importPDF(imported)
        let reopened = Library(directory: directory)
        XCTAssertEqual(reopened.books.first?.id, imported.book.id)
        XCTAssertEqual(try Data(contentsOf: reopened.sourceURL(for: imported.book.id)), imported.data)
    }
}
