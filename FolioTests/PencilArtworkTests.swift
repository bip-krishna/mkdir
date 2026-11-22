import PencilKit
import PDFKit
import XCTest
@testable import Folio

final class PencilArtworkTests: XCTestCase {
    @MainActor
    func testWhiteInkStaysWhiteWhenSystemAppearanceIsDark() throws {
        let spline = stroke(at: [CGPoint(x: 14, y: 20), CGPoint(x: 42, y: 28), CGPoint(x: 66, y: 20)])
        let white = PKStroke(ink: PKInk(.pen, color: .white), path: spline.path)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 320,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let draw = { PencilArtwork.draw(PKDrawing(strokes: [white]), in: ctx, scale: 2) }
        #if os(macOS)
        try XCTUnwrap(NSAppearance(named: .darkAqua)).performAsCurrentDrawingAppearance(draw)
        #else
        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent(draw)
        #endif
        let bytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        let hasWhite = (0..<(80 * 60)).contains { pixel in
            let i = pixel * 4
            return bytes[i] > 220 && bytes[i + 1] > 220 && bytes[i + 2] > 220 && bytes[i + 3] > 220
        }
        XCTAssertTrue(hasWhite)
    }

    private func stroke(at locations: [CGPoint]) -> PKStroke {
        let points = locations.enumerated().map { index, location in
            let width = CGFloat(2 + 4 * index)
            return PKStrokePoint(location: location, timeOffset: Double(index) / 60,
                                 size: CGSize(width: width, height: width), opacity: 1,
                                 force: 0.7, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .blue),
                        path: PKStrokePath(controlPoints: points, creationDate: Date()),
                        transform: CGAffineTransform(translationX: 7, y: 4))
    }

    func testNativeStrokeAndDotSurviveZoomStorageAndMove() throws {
        let tip = CGPoint(x: 20, y: 34)
        let mark = Mark(pencilStroke: stroke(at: [tip]), pageScale: 2,
                        pigment: .cobalt, width: 4, highlighted: false)
        let saved = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(mark))
        let source = try XCTUnwrap(saved.pencilDrawing?.strokes.first)
        XCTAssertEqual(source.path.count, 1)
        XCTAssertEqual(saved.points, [CGPoint(x: 54, y: 76)])
        XCTAssertTrue(saved.hits(CGPoint(x: 54, y: 76)))
        let moved = saved.translated(by: CGSize(width: -6, height: 12))
        let restored = try XCTUnwrap(moved.pencilDrawing?.strokes.first)
        XCTAssertEqual(moved.id, saved.id)
        XCTAssertEqual(moved.points, [CGPoint(x: 48, y: 88)])
        XCTAssertEqual(restored.renderBounds.midX, source.renderBounds.midX - 6, accuracy: 0.05)
        XCTAssertEqual(restored.renderBounds.midY, source.renderBounds.midY + 12, accuracy: 0.05)
        XCTAssertEqual(restored.path.first?.size, source.path.first?.size)
    }

    @MainActor
    func testLinkedPDFReopensWithNativeBrushAppearanceAndEditablePath() async throws {
        let size = CGSize(width: 200, height: 160)
        let empty = Book(title: "Pen sample", cover: .fern, pages: [Leaf(stock: .plain, pdfSize: size)])
        let original = try PDFExchange.render(empty, source: nil).data
        try await checkLinkedAppearance(original: original)

        let rotated = try XCTUnwrap(PDFDocument(data: original))
        let sourcePage = try XCTUnwrap(rotated.page(at: 0))
        sourcePage.setBounds(CGRect(x: 9, y: 10, width: 174, height: 140), for: .cropBox)
        sourcePage.rotation = 90
        try await checkLinkedAppearance(original: XCTUnwrap(rotated.dataRepresentation()))
    }

    @MainActor
    private func checkLinkedAppearance(original: Data) async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try original.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var book = try PDFExchange.decode(original, title: "Pen sample").book
        let size = book.pages[0].size
        let curve = stroke(at: [CGPoint(x: 15, y: 45), CGPoint(x: 38, y: 30),
                                CGPoint(x: 74, y: 88), CGPoint(x: 130, y: 52)])
        let mark = Mark(pencilStroke: curve, pageScale: 1, pigment: .cobalt, width: 3, highlighted: false)
        book.pages[0].ink = [mark]
        let source = try XCTUnwrap(CGPDFDocument(url as CFURL))
        let flat = try PDFExchange.render(book, source: source).data
        let linked = try await LinkedPDFRendering.render(book, original: url)
        let page = try XCTUnwrap(PDFDocument(data: linked)?.page(at: 0))
        let note = try XCTUnwrap(page.annotations.first)
        XCTAssertEqual(page.annotations.count, 1)
        XCTAssertEqual(note.type, "Ink")
        XCTAssertTrue(note.hasAppearanceStream)
        XCTAssertEqual(note.paths?.count, 1)

        let flatPage = try XCTUnwrap(PDFDocument(data: flat)?.page(at: 0))
        let expected = try bluePixels(size: size) { flatPage.draw(with: .cropBox, to: $0) }
        let actual = try bluePixels(size: size) { page.draw(with: .cropBox, to: $0) }
        XCTAssertGreaterThan(expected.count, 100)
        let agreement = Double(actual.intersection(expected).count) / Double(max(1, expected.union(actual).count))
        XCTAssertGreaterThan(agreement, 0.93, "Ordinary PDF readers should display the same footprint as the notebook export.")

        // Compare to a full-page PencilKit render independent of Folio's crop, scale,
        // and coordinate transforms. Inverting a stroke inside its bounds is visible here.
        let frame = CGRect(origin: .zero, size: size)
        let native = PKDrawing(strokes: [curve]).image(from: frame, scale: 2)
        #if os(macOS)
        let bitmap = try XCTUnwrap(native.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #else
        let bitmap = try XCTUnwrap(native.cgImage)
        #endif
        let live = try bluePixels(size: size) { $0.draw(bitmap, in: frame) }
        let fidelity = Double(live.intersection(expected).count) / Double(max(1, live.union(expected).count))
        XCTAssertGreaterThan(fidelity, 0.90, "Lifting the Pencil should keep the native stroke in place.")
    }

    @MainActor
    private func bluePixels(size: CGSize, draw: (CGContext) -> Void) throws -> Set<Int> {
        let width = Int(size.width) * 2
        let height = Int(size.height) * 2
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.scaleBy(x: 2, y: 2)
        draw(ctx)
        let bytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        var blue = Set<Int>()
        for pixel in 0..<(width * height) {
            let offset = pixel * 4
            if Int(bytes[offset + 2]) > Int(bytes[offset]) + 40,
               Int(bytes[offset + 2]) > Int(bytes[offset + 1]) + 40 {
                blue.insert(pixel)
            }
        }
        return blue
    }
}
