import Foundation

struct NotebookDriveLink: Codable, Equatable, Sendable {
    let accountID: String
    var fileID: String?
    var baseline: Data?
    var revision = 1
    var savedRevision = 0
    var automatic = true

    var hasChanges: Bool { revision != savedRevision }
}

struct DriveNotebookFile: Decodable, Identifiable, Sendable {
    static let fields = "id,name,sha256Checksum,appProperties"
    let id: String
    let name: String
    let sha256Checksum: String?
    let appProperties: [String: String]?

    var notebookID: UUID? {
        guard appProperties?["folioKind"] == "notebook", let identifier = appProperties?["folioBookID"] else { return nil }
        return UUID(uuidString: identifier)
    }

    var title: String { name.hasSuffix(".folio") ? String(name.dropLast(6)) : name }
}

struct DriveNotebookDocument: Codable, Sendable {
    let version: Int
    let id: UUID
    let title: String
    let cover: Cover
    let pages: [Leaf]
    let modified: Date

    init(_ book: Book) throws {
        guard book.canSyncNotebook else { throw DriveNotebookIssue.unsupported }
        version = 1
        id = book.id
        title = book.title
        cover = book.cover
        pages = book.pages
        modified = book.modified
    }

    var filename: String { title + ".folio" }

    func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    @concurrent static func makeSave(_ book: Book, revision: Int) async throws -> PendingNotebookSave {
        let document = try Self(book)
        return PendingNotebookSave(revision: revision, data: try document.encode(), filename: document.filename)
    }

    @concurrent static func read(_ bytes: Data, expected id: UUID) async throws -> Self {
        let notebook = try JSONDecoder().decode(Self.self, from: bytes)
        guard notebook.version == 1, notebook.id == id,
              !notebook.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !notebook.pages.isEmpty, notebook.pages.allSatisfy({ $0.pdfPage == nil && $0.pdfSize == nil }),
              Set(notebook.pages.map(\.id)).count == notebook.pages.count else { throw DriveNotebookIssue.invalid }
        return notebook
    }

    func book() -> Book { Book(id: id, title: title, cover: cover, pages: pages, modified: modified) }
}

struct PendingNotebookSave: Codable, Sendable {
    let revision: Int
    let data: Data
    let filename: String
}

enum DriveNotebookIssue: LocalizedError {
    case unsupported, invalid, localID, signIn

    var errorDescription: String? {
        switch self {
        case .unsupported: "Drive notebook sync is available for notebooks created in Folio. Linked PDFs use their own auto-save."
        case .invalid: "This Drive file isn’t a supported Folio notebook."
        case .localID: "This notebook already exists locally. Open it from your bookshelf or download the Drive version as a separate copy."
        case .signIn: "Sign in with Google under Cloud Files before uploading this notebook."
        }
    }
}

protocol DriveNotebookStore: Sendable {
    func reserveNotebookID(accountID: String) async throws -> String
    func downloadNotebook(file: DriveNotebookFile, accountID: String) async throws -> Data
    func saveNotebook(_ record: PendingNotebookSave, notebookID: UUID, link: NotebookDriveLink, fileID: String) async throws
}
