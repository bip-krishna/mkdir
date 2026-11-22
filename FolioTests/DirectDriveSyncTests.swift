import PDFKit
import Testing
@testable import Folio

@MainActor
struct DirectDriveSyncTests {
    @Test func queuedEditsSaveBackToTheSamePDFAndSurviveReopen() async throws {
        let shelf = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: shelf) }
        let sample = Book(title: "Original", cover: .indigo, pages: [Leaf(text: "Beginning")])
        let bytes = try PDFExchange.render(sample, source: nil).data
        let source = DrivePDFSource(accountID: "account-a", fileID: "file-123")
        let remote = TestDrivePDF(source: source, bytes: bytes)
        let library = Library(directory: shelf, drivePDFs: remote)
        let id = try await library.openDrivePDF(source, asCopy: false)
        #expect(try await library.openDrivePDF(source, asCopy: false) == id)
        library.setAutomatic(false, for: id)
        var book = try #require(library.books.first)
        book.pages[0].text = "Updated in Folio"
        library.update(book)
        library.flushAll()

        let reopened = Library(directory: shelf, drivePDFs: remote)
        #expect(reopened.books.first?.link?.drive == source)
        #expect(reopened.books.first?.link?.hasChanges == true)
        await reopened.syncNow(id)
        let remoteData = await remote.bytes
        let pdf = try #require(PDFDocument(data: remoteData))
        #expect(pdf.page(at: 0)?.annotations.compactMap(\.contents) == ["Updated in Folio"])
        #expect(await remote.writes == 1)
        #expect(reopened.books.first?.link?.hasChanges == false)

        // A different revision stops write-back and keeps the local edit.
        await remote.replace(bytes)
        var changed = try #require(reopened.books.first)
        changed.pages[0].text = "Local changes"
        reopened.update(changed)
        await reopened.syncNow(id)
        #expect(reopened.syncState[id] == .conflict)
        #expect(reopened.books.first?.pages.first?.text == "Local changes")
        #expect(await remote.bytes == bytes)
        #expect(await remote.writes == 1)
    }
}

private actor TestDrivePDF: DrivePDFStore {
    let source: DrivePDFSource
    private(set) var bytes: Data
    private(set) var writes = 0

    init(source: DrivePDFSource, bytes: Data) { self.source = source; self.bytes = bytes }

    func download(_ requested: DrivePDFSource, editing: Bool) throws -> (DrivePDF, Data) {
        guard requested == source else { throw DriveIssue.permission }
        let file = DrivePDF(id: source.fileID, name: "Test PDF.pdf", mimeType: "application/pdf", trashed: false,
                            sha256Checksum: nil, capabilities: .init(canModifyContent: true, canDownload: true))
        return (file, bytes)
    }

    func write(_ data: Data, digest: Data, baseline: Data, to requested: DrivePDFSource) throws {
        guard requested == source else { throw DriveIssue.permission }
        guard LinkedPDF.digest(bytes) == baseline else { throw LinkIssue.changed }
        bytes = data
        writes += 1
    }

    func replace(_ data: Data) { bytes = data }
}
