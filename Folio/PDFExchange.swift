import CoreGraphics
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum PDFIssue: LocalizedError {
    case unreadable, locked, empty, invalidPage, cannotWrite, missingSource
    var errorDescription: String? {
        switch self {
        case .unreadable: "This file could not be opened as a PDF."
        case .locked: "Import an unlocked PDF with permission to copy its pages."
        case .empty: "This PDF has no pages."
        case .invalidPage: "A page in this PDF has invalid dimensions."
        case .cannotWrite: "Folio couldn’t create the PDF."
        case .missingSource: "The original PDF pages could not be loaded."
        }
    }
}

struct ImportedPDF {
    let book: Book
    let data: Data
}

enum PDFExchange {
    @concurrent static func readFile(_ url: URL) async throws -> ImportedPDF {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try decode(coordinatedRead(url), title: url.deletingPathExtension().lastPathComponent)
    }

    static func coordinatedRead(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { local in
            result = Result { try Data(contentsOf: local) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw PDFIssue.unreadable }
        return try result.get()
    }

    static func decode(_ data: Data, title: String) throws -> ImportedPDF {
        guard let document = PDFDocument(data: data) else { throw PDFIssue.unreadable }
        guard !document.isLocked, document.allowsCopying else { throw PDFIssue.locked }
        guard document.pageCount > 0 else { throw PDFIssue.empty }
        let hasAnnotations = (0..<document.pageCount).contains { !(document.page(at: $0)?.annotations.isEmpty ?? true) }
        let background: Data
        if hasAnnotations {
            guard let flattened = document.dataRepresentation(options: [PDFDocumentWriteOption.burnInAnnotationsOption: true]) else { throw PDFIssue.unreadable }
            background = flattened
        } else { background = data }
        guard let provider = CGDataProvider(data: background as CFData), let source = CGPDFDocument(provider) else { throw PDFIssue.unreadable }
        let pages = try (1...document.pageCount).map { index -> Leaf in
            guard let page = source.page(at: index) else { throw PDFIssue.invalidPage }
            let box = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
            guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { throw PDFIssue.invalidPage }
            let sideways = page.rotationAngle % 180 != 0
            let size = sideways ? CGSize(width: box.height, height: box.width) : box.size
            return Leaf(stock: .plain, pdfPage: index, pdfSize: size)
        }
        return ImportedPDF(book: Book(title: title, cover: .indigo, pages: pages), data: background)
    }

    @concurrent static func export(_ book: Book, sourceURL: URL) async throws -> PDFFile {
        let source = book.pages.contains { $0.pdfPage != nil } ? CGPDFDocument(sourceURL as CFURL) : nil
        return try render(book, source: source)
    }

    static func render(_ book: Book, source: CGPDFDocument?) throws -> PDFFile {
        let bytes = NSMutableData()
        guard let consumer = CGDataConsumer(data: bytes),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, [kCGPDFContextTitle: book.title] as CFDictionary) else { throw PDFIssue.cannotWrite }
        for leaf in book.pages {
            let background = leaf.pdfPage.flatMap { source?.page(at: $0) }
            if leaf.pdfPage != nil && background == nil { throw PDFIssue.missingSource }
            var box = CGRect(origin: .zero, size: leaf.size)
            let boxData = Data(bytes: &box, count: MemoryLayout<CGRect>.size)
            ctx.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: box.height)
            ctx.scaleBy(x: 1, y: -1)
            Paper.draw(leaf, in: ctx, source: background, inkScale: 4)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return PDFFile(data: bytes as Data)
    }
}

struct PDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw PDFIssue.unreadable }
        data = contents
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
