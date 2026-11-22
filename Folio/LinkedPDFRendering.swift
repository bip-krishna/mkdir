import PDFKit
import PencilKit

#if os(macOS)
private typealias InkPath = NSBezierPath
private typealias InkColor = NSColor
private typealias PageFont = NSFont
#else
private typealias InkPath = UIBezierPath
private typealias InkColor = UIColor
private typealias PageFont = UIFont
#endif

enum LinkedPDFRendering {
    static func editableDocument(_ data: Data) throws -> PDFDocument {
        guard let doc = PDFDocument(data: data) else { throw PDFIssue.unreadable }
        guard !doc.isEncrypted, doc.allowsCommenting, doc.allowsDocumentChanges else { throw LinkIssue.protectedPDF }
        if let catalog = doc.documentRef?.catalog {
            var permissions: CGPDFDictionaryRef?
            var form: CGPDFDictionaryRef?
            var flags = 0
            if CGPDFDictionaryGetDictionary(catalog, "Perms", &permissions) { throw LinkIssue.protectedPDF }
            if CGPDFDictionaryGetDictionary(catalog, "AcroForm", &form), let form,
               CGPDFDictionaryGetInteger(form, "SigFlags", &flags), flags != 0 { throw LinkIssue.protectedPDF }
        }
        return doc
    }

    // Always build from the private original. Removing or undoing a Folio stroke
    // therefore removes it from the next save without duplicating earlier markup.
    @concurrent static func render(_ book: Book, original: URL) async throws -> Data {
        let data = try Data(contentsOf: original)
        #if os(macOS)
        // PDFKit creates AppKit-backed annotation adaptors when it writes markup.
        // Keep their creation and destruction on the main actor.
        return try await MainActor.run { try encode(book, original: data) }
        #else
        return try encode(book, original: data)
        #endif
    }

    private static func encode(_ book: Book, original: Data) throws -> Data {
        let doc = try editableDocument(original)
        let originalCount = doc.pageCount
        for (index, leaf) in book.pages.enumerated() {
            if let number = leaf.pdfPage {
                guard number == index + 1, index < originalCount, let page = doc.page(at: index),
                      let reference = page.pageRef else { throw PDFIssue.missingSource }
                let rect = CGRect(origin: .zero, size: leaf.size)
                let inverse = reference.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true).inverted()
                func point(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: p.x, y: rect.height - p.y).applying(inverse)
                }
                for block in leaf.allText {
                    let used = leaf.occupiedArea(for: block)
                    let area = leaf.textArea(for: block)
                    let upright = CGRect(x: used.minX, y: rect.height - used.maxY,
                                         width: min(area.width, used.width + 4), height: used.height)
                    let bounds = upright.applying(inverse).standardized
                    let note = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
                    note.contents = block.text
                    note.font = PageFont(name: "Georgia", size: 17)
                    note.fontColor = .black
                    note.color = .clear
                    let border = PDFBorder()
                    border.lineWidth = 0
                    note.border = border
                    note.setValue(page.rotation, forAnnotationKey: PDFAnnotationKey(rawValue: "/Rotate"))
                    page.addAnnotation(note)
                }
                for mark in leaf.ink ?? [] {
                    let pageScale = hypot(inverse.a, inverse.b)
                    if let drawing = mark.pencilDrawing {
                        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.height)
                        let transform = flip.concatenating(inverse)
                        let bounds = drawing.bounds.applying(transform).standardized
                        let annotation = PencilInkAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
                        annotation.drawing = drawing
                        annotation.pageToPDF = transform
                        addInk([mark.points.map(point)], width: mark.width * pageScale,
                               mark: mark, to: page, appearance: annotation)
                        continue
                    }
                    // PDF InkList permits many paths, but only one border width.
                    // Group equal widths so even long strokes use few annotations.
                    let layers = Dictionary(grouping: mark.inkRuns, by: \.width)
                    for (width, runs) in layers.sorted(by: { $0.key < $1.key }) {
                        let paths = runs.map { $0.points.map(point) }
                        let lineWidth = width * pageScale
                        addInk(paths, width: lineWidth, mark: mark, to: page)
                    }
                }
            } else {
                guard index >= originalCount else { throw PDFIssue.invalidPage }
                let sheet = Book(title: book.title, cover: book.cover, pages: [leaf])
                let pdf = try PDFExchange.render(sheet, source: nil)
                guard let newPage = PDFDocument(data: pdf.data)?.page(at: 0) else { throw PDFIssue.cannotWrite }
                doc.insert(newPage, at: index)
            }
        }
        guard doc.pageCount == book.pages.count, let bytes = doc.dataRepresentation() else { throw PDFIssue.cannotWrite }
        return bytes
    }

    private static func addInk(_ paths: [[CGPoint]], width: CGFloat, mark: Mark, to page: PDFPage,
                               appearance: PDFAnnotation? = nil) {
        var bounds = CGRect.null
        for path in paths {
            for point in path { bounds = bounds.union(CGRect(origin: point, size: .zero)) }
        }
        guard !bounds.isNull else { return }
        bounds = appearance?.bounds ?? bounds.insetBy(dx: -width, dy: -width)
        let ink = appearance ?? PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        for points in paths {
            guard let first = points.first else { continue }
            func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - bounds.minX, y: p.y - bounds.minY) }
            let path = InkPath()
            path.move(to: local(first))
            func line(to point: CGPoint) {
                #if os(macOS)
                path.line(to: local(point))
                #else
                path.addLine(to: local(point))
                #endif
            }
            for end in points.dropFirst() { line(to: end) }
            if points.count == 1 { line(to: CGPoint(x: first.x + 0.01, y: first.y)) }
            ink.add(path)
        }
        let border = PDFBorder()
        border.lineWidth = width
        ink.border = border
        #if os(macOS)
        ink.color = InkColor(cgColor: mark.inkColor) ?? .black
        #else
        ink.color = InkColor(cgColor: mark.inkColor)
        #endif
        page.addAnnotation(ink)
    }
}

// A PDF ink annotation has a centerline and one border width. Its appearance
// stream also carries the shape, variable width, and texture rendered by PencilKit.
private final class PencilInkAnnotation: PDFAnnotation {
    var drawing = PKDrawing()
    var pageToPDF = CGAffineTransform.identity

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.concatenate(pageToPDF)
        PencilArtwork.draw(drawing, in: context, scale: 4)
    }
}
