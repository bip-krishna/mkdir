import XCTest
@testable import Folio

@MainActor
final class LibraryTests: XCTestCase {
    func testRenameAndDeleteWithPendingEdits() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = Library(directory: directory)
        let id = try XCTUnwrap(library.create(title: "Old title", cover: .fern, stock: .plain))
        library.rename(id, to: "  Revised  ")
        XCTAssertEqual(Library(directory: directory).books.first?.title, "Revised")
        var book = try XCTUnwrap(library.books.first)
        book.pages[0].text = "Unflushed"
        library.update(book)
        library.delete(id)
        library.flushAll()
        XCTAssertTrue(Library(directory: directory).books.isEmpty)
    }

    func testNotebookSurvivesReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = Library(directory: directory)
        XCTAssertNil(library.create(title: "   ", cover: .fern, stock: .dots))
        let id = try XCTUnwrap(library.create(title: "  Field notes  ", cover: .clay, stock: .grid))
        var book = try XCTUnwrap(library.books.first)
        book.pages[0].text = "Graphite study"
        library.update(book)
        library.flushAll()
        let reopened = try XCTUnwrap(Library(directory: directory).books.first)
        XCTAssertEqual(reopened.id, id)
        XCTAssertEqual(reopened.title, "Field notes")
        XCTAssertEqual(reopened.pages[0].stock, .grid)
        XCTAssertEqual(reopened.pages[0].text, "Graphite study")
    }
}
