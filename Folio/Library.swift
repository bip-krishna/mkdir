import SwiftUI

enum Stock: String, CaseIterable, Codable, Identifiable {
    case plain, ruled, grid, dots, midnight
    var id: Self { self }
    var label: String { self == .midnight ? "Midnight dots" : rawValue.capitalized }
}

enum Cover: String, CaseIterable, Codable, Identifiable {
    case fern, saffron, clay, indigo
    var id: Self { self }
}

struct Leaf: Identifiable, Codable {
    var id = UUID()
    var stock: Stock = .ruled
    var text = ""
    var textBlocks: [PageText]?
    // Earlier notebooks have no ink layer.
    var ink: [Mark]?
    var mathLinks: [LiveMathLink]?
    var pdfPage: Int?
    var pdfSize: CGSize?
    var canvasTile: CanvasTile?
    var size: CGSize { pdfSize ?? CGSize(width: 612, height: 792) }
}

enum PageScrolling: String, CaseIterable, Codable, Identifiable {
    case paged, continuous, endless, canvas

    var id: Self { self }
    var label: String {
        switch self {
        case .paged: "Page by page"
        case .continuous: "Continuous"
        case .endless: "Endless paper"
        case .canvas: "Free canvas"
        }
    }
}

struct Book: Identifiable, Codable {
    var id = UUID()
    var title: String
    var cover: Cover
    var pages: [Leaf]
    var modified = Date()
    var link: PDFLink?
    var scrolling: PageScrolling?
    var notebookDrive: NotebookDriveLink?

    var canSyncNotebook: Bool {
        link == nil && !pages.isEmpty && pages.allSatisfy { $0.pdfPage == nil && $0.pdfSize == nil }
    }
}

@MainActor @Observable
final class Library {
    private(set) var books: [Book] = []
    private let directory: URL
    let googleDrive: GoogleDrive
    private let drivePDFs: any DrivePDFStore
    private let driveNotebooks: any DriveNotebookStore
    private var openNotebooks: [UUID: Int] = [:]
    private var refreshingNotebooks = false
    var problem: String?
    private var pending: [UUID: Task<Void, Never>] = [:]
    private var dirty: Set<UUID> = []
    private var scheduled: [UUID: Task<Void, Never>] = [:]
    private var retrySeconds: [UUID: Int] = [:]
    private(set) var syncState: [UUID: PDFSyncState] = [:]

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Folio/Books"),
         drivePDFs: (any DrivePDFStore)? = nil, driveNotebooks: (any DriveNotebookStore)? = nil) {
        let googleDrive = GoogleDrive()
        self.googleDrive = googleDrive
        self.drivePDFs = drivePDFs ?? googleDrive
        self.driveNotebooks = driveNotebooks ?? googleDrive
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                where file.pathExtension == "json" {
                do {
                    let book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: file))
                    guard !book.pages.isEmpty, file.deletingPathExtension().lastPathComponent == book.id.uuidString else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    books.append(book)
                } catch { problem = "Couldn’t read \(file.lastPathComponent). Its file is still in your library." }
            }
            books.sort { $0.modified > $1.modified }
            resumeLinkedSaves()
        } catch { problem = error.localizedDescription }
    }

    @discardableResult
    func create(title: String, cover: Cover, stock: Stock) -> UUID? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let book = Book(title: cleanTitle, cover: cover, pages: [Leaf(stock: stock)])
        return insert(book) ? book.id : nil
    }

    func sourceURL(for id: UUID) -> URL { directory.appending(path: id.uuidString + ".pdf") }

    func importPDF(_ pdf: ImportedPDF) throws {
        let url = sourceURL(for: pdf.book.id)
        try pdf.data.write(to: url, options: .atomic)
        do { try write(pdf.book) } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        books.insert(pdf.book, at: 0)
    }

    private func insert(_ book: Book) -> Bool {
        do {
            try write(book)
            books.insert(book, at: 0)
            return true
        } catch { problem = error.localizedDescription; return false }
    }

    func update(_ book: Book) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        var updated = book
        updated.link = books[index].link
        updated.link?.revision += 1
        updated.notebookDrive = books[index].notebookDrive
        updated.notebookDrive?.revision += 1
        updated.modified = Date()
        books[index] = updated
        dirty.insert(book.id)
        scheduleSync(book.id)
        pending[book.id]?.cancel()
        pending[book.id] = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            flush(book.id)
        }
    }

    @discardableResult
    func setScrolling(_ mode: PageScrolling, in id: UUID) -> Bool {
        guard var book = books.first(where: { $0.id == id }) else { return false }
        book.scrolling = mode
        // A viewing preference does not change the original PDF.
        do {
            try store(book)
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    func rename(_ id: UUID, to title: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var book = books.first(where: { $0.id == id }) else { return }
        book.title = name
        book.modified = Date()
        book.notebookDrive?.revision += 1
        do {
            try store(book)
            scheduleSync(id)
        } catch { problem = error.localizedDescription }
    }

    func delete(_ id: UUID) {
        guard books.contains(where: { $0.id == id }), canChangeLink(id) else { return }
        do {
            try FileManager.default.removeItem(at: directory.appending(path: id.uuidString + ".json"))
            pending.removeValue(forKey: id)?.cancel()
            dirty.remove(id)
            books.removeAll { $0.id == id }
            cancelScheduled(id)
            syncState[id] = nil
            try removeLinkFiles(id)
            let notebookOutbox = notebookOutboxURL(id)
            if FileManager.default.fileExists(atPath: notebookOutbox.path) {
                try FileManager.default.removeItem(at: notebookOutbox)
            }
            let background = sourceURL(for: id)
            if FileManager.default.fileExists(atPath: background.path) { try FileManager.default.removeItem(at: background) }
        } catch { problem = error.localizedDescription }
    }

    func flushAll() { for id in Array(dirty) { flush(id) } }

    private func flush(_ id: UUID) {
        pending.removeValue(forKey: id)?.cancel()
        guard dirty.contains(id), let book = books.first(where: { $0.id == id }) else { return }
        do { try write(book); dirty.remove(id) } catch { problem = error.localizedDescription }
    }

    private func write(_ book: Book) throws {
        try JSONEncoder().encode(book).write(to: directory.appending(path: book.id.uuidString + ".json"), options: .atomic)
    }
}

enum PDFSyncState: Equatable {
    case saving, conflict, needsAccess(String), waiting(String)
}

// The exact bytes in this record are replayable if the provider accepted a save
// just before Folio quit. A freshly encoded PDF can have a different digest.
struct PendingPDFSave: Codable {
    let revision: Int
    let data: Data
}

extension Library {
    private func store(_ book: Book) throws {
        try write(book)
        if let i = books.firstIndex(where: { $0.id == book.id }) { books[i] = book }
        dirty.remove(book.id)
    }

    private func originalURL(_ id: UUID) -> URL { directory.appending(path: id.uuidString + ".original.pdf") }
    private func outboxURL(_ id: UUID) -> URL { directory.appending(path: id.uuidString + ".outbox") }

    private func removeLinkFiles(_ id: UUID) throws {
        for url in [originalURL(id), outboxURL(id)] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func canChangeLink(_ id: UUID) -> Bool {
        guard syncState[id] == .saving else { return true }
        problem = "A PDF save is in progress. Try again when it finishes."
        return false
    }

    @concurrent private static func preparePDF(_ bytes: Data, title: String, linked: Bool = true) async throws -> ImportedPDF {
        if linked { _ = try LinkedPDFRendering.editableDocument(bytes) }
        return try PDFExchange.decode(bytes, title: title)
    }

    func openLinked(_ url: URL) async throws -> UUID {
        let selected = try await LinkedPDF.open(url)
        let imported = try await Self.preparePDF(selected.data, title: url.deletingPathExtension().lastPathComponent)
        // Recheck after suspension, including when two windows pick the same file.
        for book in books {
            if let link = book.link, let previous = try? LinkedPDF.resolve(link),
               previous.url.standardizedFileURL == url.standardizedFileURL {
                try renewAccess(book.id, selected: selected.link)
                return book.id
            }
        }
        return try addLinked(imported, original: selected.data, link: selected.link)
    }

    func openDrivePDF(_ source: DrivePDFSource, asCopy: Bool) async throws -> UUID {
        if !asCopy, let existing = books.first(where: { $0.link?.drive == source }) { return existing.id }
        let (file, data) = try await drivePDFs.download(source, editing: !asCopy)
        let title = (file.name as NSString).deletingPathExtension
        if asCopy {
            let imported = try await Self.preparePDF(data, title: title, linked: false)
            try importPDF(imported)
            return imported.book.id
        }
        let imported = try await Self.preparePDF(data, title: title)
        if let existing = books.first(where: { $0.link?.drive == source }) { return existing.id }
        let link = PDFLink(filename: file.name, baseline: LinkedPDF.digest(data), drive: source)
        return try addLinked(imported, original: data, link: link)
    }

    func resumeDriveSaves(account: DriveAccount) {
        for book in books where book.link?.drive?.accountID == account.permissionId ||
            book.notebookDrive?.accountID == account.permissionId {
            if case .needsAccess = syncState[book.id] { syncState[book.id] = nil }
            scheduleSync(book.id)
        }
    }

    private func addLinked(_ imported: ImportedPDF, original: Data, link: PDFLink) throws -> UUID {
        var book = imported.book
        book.link = link
        try original.write(to: originalURL(book.id), options: .atomic)
        do { try importPDF(ImportedPDF(book: book, data: imported.data)) }
        catch { try? FileManager.default.removeItem(at: originalURL(book.id)); throw error }
        return book.id
    }

    func reconnect(_ id: UUID, to url: URL) async throws {
        let selected = try await LinkedPDF.open(url)
        try renewAccess(id, selected: selected.link)
    }

    private func renewAccess(_ id: UUID, selected: PDFLink) throws {
        guard var book = books.first(where: { $0.id == id }), var link = book.link,
              link.drive == nil, selected.drive == nil else { throw LinkIssue.reconnect }
        guard canChangeLink(id) else { return }
        if link.baseline != selected.baseline {
            let record = try pendingSave(for: book)
            guard let record, LinkedPDF.digest(record.data) == selected.baseline else { throw LinkIssue.changed }
        }
        link.bookmark = selected.bookmark
        link.filename = selected.filename
        book.link = link
        try store(book)
        syncState[id] = nil
        scheduleSync(id)
    }

    func setAutomatic(_ enabled: Bool, for id: UUID) {
        guard var book = books.first(where: { $0.id == id }), book.link != nil || book.notebookDrive != nil else { return }
        book.link?.automatic = enabled
        book.notebookDrive?.automatic = enabled
        do {
            try store(book)
            cancelScheduled(id)
            if enabled { scheduleSync(id) }
        } catch { problem = error.localizedDescription }
    }

    func unlink(_ id: UUID) {
        guard var book = books.first(where: { $0.id == id }), canChangeLink(id) else { return }
        book.link = nil
        do {
            try store(book)
            cancelScheduled(id)
            syncState[id] = nil
            try removeLinkFiles(id)
        } catch { problem = error.localizedDescription }
    }

    func resumeLinkedSaves() {
        for book in books where book.link?.hasChanges == true || book.notebookDrive?.hasChanges == true {
            if case .waiting = syncState[book.id] { cancelScheduled(book.id) }
            scheduleSync(book.id)
        }
    }

    private func cancelScheduled(_ id: UUID) {
        scheduled.removeValue(forKey: id)?.cancel()
        retrySeconds[id] = nil
    }

    private func scheduleSync(_ id: UUID, after seconds: Int = 2) {
        guard scheduled[id] == nil, let book = books.first(where: { $0.id == id }) else { return }
        let pdf = book.link
        let notebook = book.notebookDrive
        guard (pdf?.automatic == true && pdf?.hasChanges == true) ||
              (notebook?.automatic == true && notebook?.hasChanges == true) else { return }
        switch syncState[id] {
        case .saving, .conflict, .needsAccess: return
        default: break
        }
        scheduled[id] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.scheduled[id] = nil
            await self?.syncNow(id)
        }
    }

    private func pendingSave(for book: Book) throws -> PendingPDFSave? {
        let url = outboxURL(book.id)
        guard let link = book.link, FileManager.default.fileExists(atPath: url.path) else { return nil }
        let record = try PropertyListDecoder().decode(PendingPDFSave.self, from: Data(contentsOf: url))
        return record.revision > link.savedRevision && record.revision <= link.revision ? record : nil
    }

    func syncNow(_ id: UUID) async {
        guard syncState[id] != .saving, let snapshot = books.first(where: { $0.id == id }) else { return }
        if snapshot.notebookDrive != nil {
            await syncNotebook(snapshot)
            return
        }
        guard let link = snapshot.link, link.hasChanges else { return }
        scheduled.removeValue(forKey: id)?.cancel()
        syncState[id] = .saving
        do {
            let record: PendingPDFSave
            if let existing = try pendingSave(for: snapshot) { record = existing }
            else {
                let bytes = try await LinkedPDFRendering.render(snapshot, original: originalURL(id))
                record = PendingPDFSave(revision: link.revision, data: bytes)
                // Make the local revision durable before any write to the provider.
                guard let current = books.first(where: { $0.id == id }) else { return }
                try store(current)
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                try encoder.encode(record).write(to: outboxURL(id), options: .atomic)
            }
            let digest = LinkedPDF.digest(record.data)
            let bookmark: Data?
            if let source = link.drive {
                try await drivePDFs.write(record.data, digest: digest, baseline: link.baseline, to: source)
                bookmark = nil
            } else {
                bookmark = try await LinkedPDF.write(record.data, digest: digest, to: link)
            }
            guard var current = books.first(where: { $0.id == id }) else { return }
            current.link?.bookmark = bookmark
            current.link?.baseline = digest
            current.link?.savedRevision = record.revision
            current.link?.lastSave = Date()
            try store(current)
            try FileManager.default.removeItem(at: outboxURL(id))
            syncState[id] = nil
            retrySeconds[id] = nil
            if record.revision < link.revision {
                await syncNow(id)
            } else { scheduleSync(id) }
        } catch { reportSyncIssue(error, id: id) }
    }

    private func reportSyncIssue(_ error: Error, id: UUID) {
        switch error {
        case LinkIssue.changed:
            syncState[id] = .conflict
        case DriveIssue.signIn, DriveIssue.permission, is LinkIssue, is DriveNotebookIssue:
            syncState[id] = .needsAccess(error.localizedDescription)
        default:
            let code = (error as NSError).code
            if (error as NSError).domain == NSCocoaErrorDomain &&
                [NSFileReadNoPermissionError, NSFileWriteNoPermissionError, NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(code) {
                syncState[id] = .needsAccess(error.localizedDescription)
            } else {
                syncState[id] = .waiting(error.localizedDescription)
                let delay = min(300, (retrySeconds[id] ?? 3) * 2)
                retrySeconds[id] = delay
                scheduleSync(id, after: delay)
            }
        }
    }
}

extension Library {
    private func notebookOutboxURL(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString + ".notebook-outbox")
    }

    func enableDriveNotebook(_ id: UUID) async throws {
        guard let account = try await googleDrive.account() else { throw DriveNotebookIssue.signIn }
        try enableDriveNotebook(id, accountID: account.permissionId)
    }

    func enableDriveNotebook(_ id: UUID, accountID: String) throws {
        guard var book = books.first(where: { $0.id == id }), book.canSyncNotebook else { throw DriveNotebookIssue.unsupported }
        if let current = book.notebookDrive {
            guard current.accountID == accountID else { throw DriveIssue.signIn }
            setAutomatic(true, for: id)
        } else {
            book.notebookDrive = NotebookDriveLink(accountID: accountID)
            try store(book)
            scheduleSync(id)
        }
    }

    private func pendingNotebook(_ id: UUID, after saved: Int, through revision: Int) throws -> PendingNotebookSave? {
        let url = notebookOutboxURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let record = try PropertyListDecoder().decode(PendingNotebookSave.self, from: Data(contentsOf: url))
        return (saved < record.revision && record.revision <= revision) ? record : nil
    }

    private func syncNotebook(_ snapshot: Book) async {
        let id = snapshot.id
        guard var link = snapshot.notebookDrive, link.hasChanges else { return }
        scheduled.removeValue(forKey: id)?.cancel()
        syncState[id] = .saving
        do {
            let record: PendingNotebookSave
            if let pending = try pendingNotebook(id, after: link.savedRevision, through: link.revision) {
                record = pending
            } else {
                record = try await DriveNotebookDocument.makeSave(snapshot, revision: link.revision)
                guard let current = books.first(where: { $0.id == id }) else { return }
                try store(current)
                try PropertyListEncoder().encode(record).write(to: notebookOutboxURL(id), options: .atomic)
            }

            let fileID: String
            if let existing = link.fileID { fileID = existing }
            else {
                fileID = try await driveNotebooks.reserveNotebookID(accountID: link.accountID)
                // Keep the reserved Drive ID on disk before trying to create the item.
                guard var current = books.first(where: { $0.id == id }) else { return }
                current.notebookDrive?.fileID = fileID
                try store(current)
                link.fileID = fileID
            }
            try await driveNotebooks.saveNotebook(record, notebookID: id, link: link, fileID: fileID)
            guard var current = books.first(where: { $0.id == id }) else { return }
            current.notebookDrive?.baseline = LinkedPDF.digest(record.data)
            current.notebookDrive?.savedRevision = record.revision
            try store(current)
            try? FileManager.default.removeItem(at: notebookOutboxURL(id))
            syncState[id] = nil
            retrySeconds[id] = nil
            scheduleSync(id)
        } catch { reportSyncIssue(error, id: id) }
    }

    func trackOpenNotebook(_ id: UUID, opening: Bool) {
        let count = openNotebooks[id, default: 0] + (opening ? 1 : -1)
        openNotebooks[id] = count > 0 ? count : nil
    }

    func openDriveNotebook(_ file: DriveNotebookFile, accountID: String,
                           asCopy: Bool = false, refreshOnly: Bool = false) async throws -> UUID {
        guard let id = file.notebookID else { throw DriveNotebookIssue.invalid }
        if !asCopy, let existing = books.first(where: { $0.id == id }) {
            guard let link = existing.notebookDrive, link.accountID == accountID, link.fileID == file.id else {
                throw DriveNotebookIssue.localID
            }
            if link.hasChanges || syncState[id] == .saving || openNotebooks[id] != nil { return id }
            if let checksum = file.sha256Checksum, let baseline = link.baseline, DriveFiles.hex(baseline) == checksum.lowercased() { return id }
        }
        let bytes = try await driveNotebooks.downloadNotebook(file: file, accountID: accountID)
        let document = try await DriveNotebookDocument.read(bytes, expected: id)
        var book = document.book()
        if asCopy {
            book.id = UUID()
            book.title += " (Drive copy)"
        } else {
            let baseline = LinkedPDF.digest(bytes)
            if let current = books.first(where: { $0.id == id }) {
                guard var link = current.notebookDrive, link.accountID == accountID, link.fileID == file.id else {
                    throw DriveNotebookIssue.localID
                }
                guard !link.hasChanges, syncState[id] != .saving, openNotebooks[id] == nil else { return id }
                link.baseline = baseline
                book.notebookDrive = link
                book.scrolling = current.scrolling
                try store(book)
                return id
            }
            if refreshOnly { return id }
            book.notebookDrive = NotebookDriveLink(accountID: accountID, fileID: file.id, baseline: baseline, revision: 0)
        }
        try write(book)
        books.insert(book, at: 0)
        return book.id
    }

    func refreshDriveNotebooks() async {
        guard !refreshingNotebooks, books.contains(where: { $0.notebookDrive != nil }) else { return }
        refreshingNotebooks = true
        defer { refreshingNotebooks = false }
        guard let account = try? await googleDrive.account(),
              let files = try? await googleDrive.listNotebooks(accountID: account.permissionId) else { return }
        await refreshDriveNotebooks(files, accountID: account.permissionId)
    }

    func refreshDriveNotebooks(_ files: [DriveNotebookFile], accountID: String) async {
        let known = Set(books.compactMap { $0.notebookDrive?.accountID == accountID ? $0.notebookDrive?.fileID : nil })
        for file in files where known.contains(file.id) {
            _ = try? await openDriveNotebook(file, accountID: accountID, refreshOnly: true)
        }
    }
}
