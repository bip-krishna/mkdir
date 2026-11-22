import PDFKit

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
                    note.border = PDFBorder()
                    note.border?.lineWidth = 0
                    note.setValue(page.rotation, forAnnotationKey: PDFAnnotationKey(rawValue: "/Rotate"))
                    page.addAnnotation(note)
                }
                for mark in leaf.ink ?? [] {
                    let points = mark.points.map(point)
                    guard let first = points.first else { continue }
                    let path = InkPath()
                    var bounds = CGRect(origin: first, size: .zero)
                    for p in points { bounds = bounds.union(CGRect(origin: p, size: .zero)) }
                    bounds = bounds.insetBy(dx: -mark.width, dy: -mark.width)
                    let local = points.map { CGPoint(x: $0.x - bounds.minX, y: $0.y - bounds.minY) }
                    path.move(to: local[0])
                    var ends = Array(local.dropFirst())
                    if ends.isEmpty { ends.append(CGPoint(x: local[0].x + 0.01, y: local[0].y)) }
                    for end in ends {
                        #if os(macOS)
                        path.line(to: end)
                        #else
                        path.addLine(to: end)
                        #endif
                    }
                    let ink = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
                    ink.add(path)
                    ink.border = PDFBorder()
                    ink.border?.lineWidth = mark.width
                    if mark.highlighted {
                        ink.color = InkColor(red: 1, green: 0.79, blue: 0.16, alpha: 0.43)
                    } else {
                        #if os(macOS)
                        ink.color = InkColor(cgColor: mark.pigment.color) ?? .black
                        #else
                        ink.color = InkColor(cgColor: mark.pigment.color)
                        #endif
                    }
                    page.addAnnotation(ink)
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
}
