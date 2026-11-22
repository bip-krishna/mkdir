import Foundation
import Testing
@testable import Folio

@MainActor
struct DriveNotebookTests {
    @Test func usersCanOpenAndEditTheSameNotebookFromTwoLibraries() async throws {
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let drive = NotebookTestDrive()
        let first = Library(directory: path.appending(path: "first"), driveNotebooks: drive)
        let second = Library(directory: path.appending(path: "second"), driveNotebooks: drive)
        let id = try #require(first.create(title: "Lab notes", cover: .fern, stock: .dots))
        var book = try #require(first.books.first)
        book.pages[0].text = "First entry"
        book.pages[0].ink = [Mark(points: [CGPoint(x: 24, y: 80), CGPoint(x: 82, y: 92)],
                                  pigment: .cobalt, width: 3, highlighted: false)]
        first.update(book)

        #expect(await drive.uploads == 0)
        try first.enableDriveNotebook(id, accountID: "same-account")
        first.setAutomatic(false, for: id)
        await first.syncNow(id)
        let file = try #require(await drive.file())
        #expect(file.name == "Lab notes.folio")
        #expect(try await second.openDriveNotebook(file, accountID: "same-account") == id)
        var downloaded = try #require(second.books.first)
        #expect(downloaded.pages[0].text == "First entry")
        #expect(downloaded.pages[0].stock == .dots)
        #expect(downloaded.pages[0].ink?.first?.points == book.pages[0].ink?.first?.points)
        #expect(downloaded.notebookDrive?.hasChanges == false)

        second.setAutomatic(false, for: id)
        downloaded.pages[0].text = "Changed on the second device"
        second.update(downloaded)
        await second.syncNow(id)
        let changed = try #require(await drive.file())
        #expect(changed.id == file.id)
        _ = try await first.openDriveNotebook(changed, accountID: "same-account")
        #expect(first.books.first?.pages[0].text == "Changed on the second device")
        #expect(await drive.creates == 1)
        #expect(await drive.uploads == 2)
    }

    @Test func interruptedCreateReusesItsIDAndAConflictKeepsBothVersions() async throws {
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let drive = NotebookTestDrive()
        await drive.dropAcknowledgement()
        let first = Library(directory: path, driveNotebooks: drive)
        let id = try #require(first.create(title: "Sketch", cover: .clay, stock: .plain))
        try first.enableDriveNotebook(id, accountID: "same-account")
        first.setAutomatic(false, for: id)
        await first.syncNow(id)
        #expect(first.books.first?.notebookDrive?.fileID == "reserved-1")
        #expect(first.books.first?.notebookDrive?.hasChanges == true)

        let reopened = Library(directory: path, driveNotebooks: drive)
        await reopened.syncNow(id)
        #expect(reopened.books.first?.notebookDrive?.hasChanges == false)
        #expect(await drive.reservations == 1)
        #expect(await drive.creates == 1)
        #expect(await drive.uploads == 1)

        var local = try #require(reopened.books.first)
        var external = local
        local.pages[0].text = "Local edits"
        external.pages[0].text = "Other device"
        reopened.update(local)
        await drive.replace(try DriveNotebookDocument(external).encode())
        await reopened.syncNow(id)
        #expect(reopened.syncState[id] == .conflict)
        #expect(reopened.books.first?.pages[0].text == "Local edits")
        let file = try #require(await drive.file())
        let copy = try await reopened.openDriveNotebook(file, accountID: "same-account", asCopy: true)
        #expect(copy != id)
        #expect(reopened.books.first(where: { $0.id == copy })?.pages[0].text == "Other device")
        #expect(reopened.books.first(where: { $0.id == copy })?.notebookDrive == nil)
        #expect(await drive.uploads == 1)
    }
}

private actor NotebookTestDrive: DriveNotebookStore {
    private var item: (id: String, book: UUID, filename: String, bytes: Data)?
    private var loseReply = false
    private(set) var uploads = 0
    private(set) var creates = 0
    private(set) var reservations = 0

    func reserveNotebookID(accountID: String) -> String {
        reservations += 1
        return "reserved-\(reservations)"
    }

    func downloadNotebook(file: DriveNotebookFile, accountID: String) throws -> Data {
        guard let item, file.id == item.id, accountID == "same-account" else { throw DriveIssue.permission }
        return item.bytes
    }

    func saveNotebook(_ record: PendingNotebookSave, notebookID: UUID, link: NotebookDriveLink, fileID: String) throws {
        guard link.accountID == "same-account" else { throw DriveIssue.permission }
        if let item {
            guard item.id == fileID, item.book == notebookID else { throw DriveIssue.permission }
            if item.bytes == record.data { return }
            guard link.baseline == LinkedPDF.digest(item.bytes) else { throw LinkIssue.changed }
        } else {
            creates += 1
        }
        item = (fileID, notebookID, record.filename, record.data)
        uploads += 1
        if loseReply {
            loseReply = false
            throw URLError(.networkConnectionLost)
        }
    }

    func dropAcknowledgement() { loseReply = true }
    func replace(_ bytes: Data) { item?.bytes = bytes }

    func file() -> DriveNotebookFile? {
        guard let item else { return nil }
        return DriveNotebookFile(id: item.id, name: item.filename, sha256Checksum: DriveFiles.hex(LinkedPDF.digest(item.bytes)),
                                 appProperties: ["folioKind": "notebook", "folioBookID": item.book.uuidString])
    }
}
