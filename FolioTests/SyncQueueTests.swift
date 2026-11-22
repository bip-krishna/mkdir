import PDFKit
import XCTest
@testable import Folio

@MainActor
final class SyncQueueTests: XCTestCase {
    private var folder: URL { URL.temporaryDirectory.appending(path: UUID().uuidString) }

    private func setupPDF(_ root: URL) throws -> URL {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "Drive drawing.pdf")
        let doc = Book(title: "Drawing", cover: .fern, pages: [Leaf(text: "Original")])
        try PDFExchange.render(doc, source: nil).data.write(to: file)
        return file
    }

    func testAutomaticSaveTargetsOriginalAndKeepsNormalNotebooksIndependent() async throws {
        let root = folder
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try setupPDF(root)
        let library = Library(directory: root.appending(path: "shelf"))
        let original = try Data(contentsOf: file)
        let id = try await library.openLinked(file)
        let second = try await library.openLinked(file)
        XCTAssertEqual(second, id)
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertTrue(library.setScrolling(.continuous, in: id))
        XCTAssertEqual(library.books.first?.link?.hasChanges, false)
        let reopened = Library(directory: root.appending(path: "shelf"))
        XCTAssertEqual(reopened.books.first?.scrolling, .continuous)
        XCTAssertEqual(try Data(contentsOf: file), original)
        var book = try XCTUnwrap(library.books.first)
        book.pages[0].text = "First"
        library.update(book)
        book.pages[0].text = "Last edit"
        library.update(book)
        for _ in 0..<100 where library.books.first?.link?.hasChanges == true {
            try await Task.sleep(for: .milliseconds(100))
        }
        let result = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertEqual(result.page(at: 0)?.annotations.compactMap(\.contents), ["Last edit"])
        XCTAssertEqual(library.books.first?.link?.hasChanges, false)
        library.unlink(id)
        let saved = try Data(contentsOf: file)
        book.pages[0].text = "Local only"
        library.update(book)
        await library.syncNow(id)
        XCTAssertNil(library.books.first?.link)
        XCTAssertEqual(try Data(contentsOf: file), saved)
        library.delete(id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testPausedChangesReopenAndConflictKeepsBothVersions() async throws {
        let root = folder
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try setupPDF(root)
        let shelf = root.appending(path: "shelf")
        let first = Library(directory: shelf)
        let id = try await first.openLinked(file)
        first.setAutomatic(false, for: id)
        var edited = try XCTUnwrap(first.books.first)
        edited.pages[0].text = "Local changes"
        first.update(edited)
        first.flushAll()
        let reopened = Library(directory: shelf)
        XCTAssertEqual(reopened.books.first?.link?.automatic, false)
        XCTAssertEqual(reopened.books.first?.link?.hasChanges, true)
        let external = Data("a newer version from another editor".utf8)
        try external.write(to: file)
        await reopened.syncNow(id)
        XCTAssertEqual(reopened.syncState[id], .conflict)
        XCTAssertEqual(try Data(contentsOf: file), external)
        XCTAssertEqual(reopened.books.first?.pages.first?.text, "Local changes")
        XCTAssertTrue(reopened.books.first?.link?.hasChanges == true)
    }

    func testReplayAfterInterruptedAcknowledgementThenSaveLatestRevision() async throws {
        let root = folder
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try setupPDF(root)
        let shelf = root.appending(path: "shelf")
        let library = Library(directory: shelf)
        let id = try await library.openLinked(file)
        library.setAutomatic(false, for: id)
        var book = try XCTUnwrap(library.books.first)
        book.pages[0].text = "Queued"
        library.update(book)
        let sent = try await LinkedPDFRendering.render(library.books[0], original: file)
        let record = PendingPDFSave(revision: 1, data: sent)
        try PropertyListEncoder().encode(record).write(to: shelf.appending(path: id.uuidString + ".outbox"))
        try sent.write(to: file)
        book.pages[0].text = "Latest"
        library.update(book)
        library.flushAll()
        let reopened = Library(directory: shelf)
        await reopened.syncNow(id)
        XCTAssertEqual(reopened.books.first?.link?.savedRevision, 2)
        XCTAssertEqual(PDFDocument(url: file)?.page(at: 0)?.annotations.compactMap(\.contents), ["Latest"])
    }
}
