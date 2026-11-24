import SwiftUI
import CoreText
import PencilKit

enum Tool: String, CaseIterable {
    case hand, pen, highlight, erase, lasso, text
    var symbol: String {
        switch self {
        case .hand: "hand.raised"
        case .pen: "pencil.tip"
        case .highlight: "highlighter"
        case .erase: "eraser"
        case .lasso: "lasso"
        case .text: "textformat"
        }
    }
}

struct Mark: Codable, Identifiable {
    var id = UUID()
    var points: [CGPoint]
    var pigment: Pigment
    var width: CGFloat
    var highlighted: Bool
    var pressures: [CGFloat]?
    var pencilDrawing: PKDrawing?
    var generatedMath: Bool? = nil

    var inkColor: CGColor {
        guard highlighted else { return pigment.color }
        // Highlighters in older notebooks always used yellow, even when a pen color was selected.
        let marker = pigment.isCustom || Pigment.markerColors.contains(pigment) ? pigment : .sunflower
        return marker.color.copy(alpha: 0.43) ?? marker.color
    }

    func translated(by offset: CGSize) -> Mark {
        var copy = self
        let transform = CGAffineTransform(translationX: offset.width, y: offset.height)
        copy.points = points.map { $0.applying(transform) }
        copy.pencilDrawing = pencilDrawing?.transformed(using: transform)
        return copy
    }

    func hits(_ point: CGPoint, tolerance: CGFloat = 8) -> Bool {
        hits(any: [point], tolerance: tolerance)
    }

    func hits(any samples: [CGPoint], tolerance: CGFloat = 8) -> Bool {
        guard !samples.isEmpty else { return false }
        if let stroke = pencilDrawing?.strokes.first {
            return stroke.hits(samples, tolerance: tolerance)
        }
        for run in inkRuns {
            guard var start = run.points.first else { continue }
            let radius = tolerance + run.width / 2
            for end in run.points {
                if Mark.hitsSegment(from: start, to: end, radii: (radius, radius), samples: samples) { return true }
                start = end
            }
        }
        return false
    }

    static func hitsSegment(from start: CGPoint, to end: CGPoint, radii: (CGFloat, CGFloat), samples: [CGPoint]) -> Bool {
        let dx = end.x - start.x, dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        return samples.contains { p in
            let along = (p.x - start.x) * dx + (p.y - start.y) * dy
            let t = lengthSquared == 0 ? 0 : min(1, max(0, along / lengthSquared))
            let radius = radii.0 + t * (radii.1 - radii.0)
            return hypot(start.x + t * dx - p.x, start.y + t * dy - p.y) <= radius
        }
    }
}

enum Paper {
    static func textSetter(_ text: String, color: CGColor = Pigment.graphite.color) -> CTFramesetter {
        let font = CTFontCreateWithName("Georgia" as CFString, 17, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let value = NSAttributedString(string: text, attributes: attrs)
        return CTFramesetterCreateWithAttributedString(value)
    }

    static func fits(_ text: String, in area: CGRect) -> Bool {
        let box = CGPath(rect: CGRect(origin: .zero, size: area.size), transform: nil)
        let frame = CTFramesetterCreateFrame(textSetter(text), CFRange(), box, nil)
        return CTFrameGetVisibleStringRange(frame).length >= text.utf16.count
    }

    static func fits(_ text: String, size: CGSize) -> Bool {
        let margin = min(40, min(size.width, size.height) * 0.08)
        return fits(text, in: CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin))
    }

    // The renderer uses page points with the origin at the upper-left.
    static func draw(_ page: Leaf, in ctx: CGContext, source: CGPDFPage? = nil, inkScale: CGFloat? = nil, precedingPaperHeight: CGFloat? = nil, precedingPaperWidth: CGFloat? = nil) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let size = page.size, rect = CGRect(origin: .zero, size: size)
        ctx.clip(to: rect)
        let dark = page.stock == .midnight && page.pdfPage == nil
        ctx.setFillColor(dark ? CGColor(srgbRed: 0.065, green: 0.067, blue: 0.085, alpha: 1)
                              : CGColor(srgbRed: 0.995, green: 0.984, blue: 0.949, alpha: 1))
        ctx.fill(rect)
        let rule = dark ? CGColor(srgbRed: 0.38, green: 0.42, blue: 0.53, alpha: 0.8)
                        : CGColor(srgbRed: 0.58, green: 0.59, blue: 0.54, alpha: 0.40)
        ctx.setStrokeColor(rule)
        ctx.setFillColor(rule)
        ctx.setLineWidth(0.65)
        if page.stock == .ruled || page.stock == .grid {
            let spacing: CGFloat = page.stock == .grid ? 20 : 28
            for y in stride(from: firstRule(spacing: spacing, after: precedingPaperHeight), to: size.height, by: spacing) {
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: size.width, y: y))
            }
            if page.stock == .grid {
                for x in stride(from: spacing, to: size.width, by: spacing) {
                    ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: size.height))
                }
            }
            ctx.strokePath()
        } else if page.stock == .dots || dark {
            for y in stride(from: firstRule(spacing: 20, after: precedingPaperHeight), to: size.height, by: 20) {
                for x in stride(from: firstRule(spacing: 20, after: precedingPaperWidth), to: size.width, by: 20) { ctx.fillEllipse(in: CGRect(x: x, y: y, width: 1.7, height: 1.7)) }
            }
        }
        if let source {
            ctx.saveGState()
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(rect)
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.concatenate(source.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
            ctx.drawPDFPage(source)
            ctx.restoreGState()
        }
        let blocks = page.allText
        if !blocks.isEmpty {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = .identity
            for block in blocks {
                let area = page.textArea(for: block)
                let box = CGRect(x: area.minX, y: size.height - area.maxY, width: area.width, height: area.height)
                let frame = CTFramesetterCreateFrame(textSetter(block.text, color: page.textInk), CFRange(), CGPath(rect: box, transform: nil), nil)
                CTFrameDraw(frame, ctx)
            }
            ctx.restoreGState()
        }
        // Render adjacent PencilKit strokes together to retain marker compositing.
        var native: [PKStroke] = []
        func flushDrawing() {
            guard !native.isEmpty else { return }
            PencilArtwork.draw(PKDrawing(strokes: native), in: ctx, scale: inkScale, within: rect)
            native.removeAll(keepingCapacity: true)
        }
        for mark in page.ink ?? [] {
            if let drawing = mark.pencilDrawing {
                native.append(contentsOf: drawing.strokes)
            } else {
                flushDrawing()
                draw(mark, in: ctx, onDarkPaper: dark)
            }
        }
        flushDrawing()
    }

    private static func firstRule(spacing: CGFloat, after offset: CGFloat?) -> CGFloat {
        guard let offset else { return spacing }
        let remainder = offset.truncatingRemainder(dividingBy: spacing)
        return remainder == 0 ? 0 : (remainder < 0 ? -remainder : spacing - remainder)
    }

    static func draw(_ mark: Mark, in ctx: CGContext, onDarkPaper: Bool = false) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let drawing = mark.pencilDrawing {
            PencilArtwork.draw(drawing, in: ctx)
            return
        }
        let color = mark.inkColor
        if mark.highlighted && !onDarkPaper { ctx.setBlendMode(.multiply) }
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for run in mark.inkRuns {
            if run.points.count == 1, let first = run.points.first {
                ctx.fillEllipse(in: CGRect(x: first.x - run.width / 2, y: first.y - run.width / 2,
                                           width: run.width, height: run.width))
            } else {
                ctx.setLineWidth(run.width)
                ctx.addLines(between: run.points)
                ctx.strokePath()
            }
        }
    }
}

// A completed stroke changes the ink layer. Keep the PDF, text, and any older
// interleaved marks in their own view so the next pen-up can reuse that backdrop.
#if os(iOS)
struct WritingPage: View {
    let page: Leaf
    let source: CGPDFPage?
    var precedingPaperHeight: CGFloat?
    var precedingPaperWidth: CGFloat?

    var body: some View {
        let marks = page.ink ?? []
        let start = marks.lastIndex { $0.pencilDrawing == nil }.map { $0 + 1 } ?? marks.startIndex
        var backdrop = page
        backdrop.ink = start == 0 ? nil : Array(marks[..<start])
        return PrintedPage(page: backdrop, source: source, rendersAsynchronously: false, precedingPaperHeight: precedingPaperHeight, precedingPaperWidth: precedingPaperWidth)
            .overlay {
                if start < marks.endIndex {
                    let strokes = marks[start...].compactMap { $0.pencilDrawing?.strokes.first }
                    Canvas { canvas, size in
                        canvas.withCGContext { ctx in
                            ctx.scaleBy(x: size.width / page.size.width, y: size.height / page.size.height)
                            PencilArtwork.draw(PKDrawing(strokes: strokes), in: ctx,
                                               within: CGRect(origin: .zero, size: page.size))
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .aspectRatio(page.size, contentMode: .fit)
    }
}
#endif

struct PagePreview: View {
    let page: Leaf
    var draft: Mark?
    var source: CGPDFPage?
    var thumbnail = false
    var precedingPaperHeight: CGFloat?
    var precedingPaperWidth: CGFloat?

    var body: some View {
        PrintedPage(page: page, source: source, rendersAsynchronously: thumbnail, precedingPaperHeight: precedingPaperHeight, precedingPaperWidth: precedingPaperWidth)
            .overlay {
                if let draft {
                    Canvas { canvas, size in
                        canvas.withCGContext { ctx in
                            ctx.scaleBy(x: size.width / page.size.width, y: size.height / page.size.height)
                            Paper.draw(draft, in: ctx, onDarkPaper: page.stock == .midnight)
                        }
                    }
                    .blendMode(draft.highlighted && page.stock != .midnight ? .multiply : .normal)
                    .allowsHitTesting(false)
                }
            }
            .aspectRatio(page.size, contentMode: .fit)
    }
}

// A moving tip invalidates only the transparent ink overlay. Repainting a PDF
// page and all of its previously saved handwriting can be expensive at 120 Hz.
private struct PrintedPage: View {
    let page: Leaf
    let source: CGPDFPage?
    let rendersAsynchronously: Bool
    let precedingPaperHeight: CGFloat?
    let precedingPaperWidth: CGFloat?

    var body: some View {
        Canvas(rendersAsynchronously: rendersAsynchronously) { canvas, size in
            canvas.withCGContext { ctx in
                ctx.scaleBy(x: size.width / page.size.width, y: size.height / page.size.height)
                Paper.draw(page, in: ctx, source: source, precedingPaperHeight: precedingPaperHeight, precedingPaperWidth: precedingPaperWidth)
            }
        }
    }
}
