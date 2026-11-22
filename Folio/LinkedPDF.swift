import CryptoKit
import Foundation

enum LinkIssue: LocalizedError {
    case changed, readOnly, reconnect, protectedPDF
    var errorDescription: String? {
        switch self {
        case .changed: "The linked PDF changed outside Folio. Your edits are saved locally. Export your version or open the updated PDF as a new notebook."
        case .readOnly: "This PDF is read-only. Choose a file you can edit in Google Drive, or import a copy."
        case .reconnect: "Folio needs access to the linked PDF again. Select the original file to reconnect."
        case .protectedPDF: "This PDF is encrypted, signed, or restricts editing. Use Import a copy for this document."
        }
    }
}

// Stored only in Folio's local notebook. The bookmark grants access to the chosen item.
struct PDFLink: Codable {
    var bookmark: Data?
    var filename: String
    var baseline: Data
    var drive: DrivePDFSource?
    var revision = 0
    var savedRevision = 0
    var automatic = true
    var lastSave: Date?

    var hasChanges: Bool { revision != savedRevision }
}

enum LinkedPDF {
    static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

    private static func bookmark(for url: URL) throws -> Data {
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = .withSecurityScope
        #else
        let options: URL.BookmarkCreationOptions = .minimalBookmark
        #endif
        return try url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func resolve(_ link: PDFLink) throws -> (url: URL, stale: Bool) {
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        guard link.drive == nil, let bookmark = link.bookmark else { throw LinkIssue.reconnect }
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
            return (url, stale)
        } catch { throw LinkIssue.reconnect }
    }

    @concurrent static func open(_ url: URL) async throws -> (data: Data, link: PDFLink) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try PDFExchange.coordinatedRead(url)
        guard try url.resourceValues(forKeys: [.isWritableKey]).isWritable == true else { throw LinkIssue.readOnly }
        let link = PDFLink(bookmark: try bookmark(for: url), filename: url.lastPathComponent, baseline: digest(data))
        return (data, link)
    }

    // Compare and replace within the same file-coordination accessor. Never create a
    // missing destination. A provider controls the subsequent upload to its server.
    @concurrent static func write(_ data: Data, digest newDigest: Data, to link: PDFLink) async throws -> Data? {
        let (url, stale) = try resolve(link)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let renewed = stale ? try bookmark(for: url) : link.bookmark
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
            result = Result {
                let current = digest(try Data(contentsOf: destination))
                if current == newDigest { return }
                guard current == link.baseline else { throw LinkIssue.changed }
                guard try destination.resourceValues(forKeys: [.isWritableKey]).isWritable == true else { throw LinkIssue.readOnly }
                try data.write(to: destination, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw PDFIssue.cannotWrite }
        try result.get()
        return renewed
    }
}
