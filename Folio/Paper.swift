import SwiftUI
import CoreText

enum Tool: String, CaseIterable {
    case hand, pen, highlight, erase, text
    var symbol: String {
        switch self {
        case .hand: "hand.raised"
        case .pen: "pencil.tip"
        case .highlight: "highlighter"
        case .erase: "eraser"
        case .text: "textformat"
        }
    }
}

enum Pigment: String, Codable, CaseIterable {
    case graphite, ocean, brick, moss
    var color: CGColor {
        switch self {
        case .graphite: CGColor(srgbRed: 0.14, green: 0.15, blue: 0.13, alpha: 1)
        case .ocean: CGColor(srgbRed: 0.16, green: 0.31, blue: 0.58, alpha: 1)
        case .brick: CGColor(srgbRed: 0.65, green: 0.24, blue: 0.16, alpha: 1)
        case .moss: CGColor(srgbRed: 0.20, green: 0.41, blue: 0.24, alpha: 1)
        }
    }
}

struct Mark: Codable, Identifiable {
    var id = UUID()
    var points: [CGPoint]
    var pigment: Pigment
    var width: CGFloat
    var highlighted: Bool

    func hits(_ p: CGPoint, tolerance: CGFloat = 8) -> Bool {
        guard let first = points.first else { return false }
        let radius = tolerance + width / 2
        var start = first
        for end in points {
            let dx = end.x - start.x, dy = end.y - start.y
            let square = dx * dx + dy * dy
            let t = square == 0 ? 0 : min(1, max(0, ((p.x-start.x)*dx + (p.y-start.y)*dy)/square))
            if hypot(start.x + t*dx - p.x, start.y + t*dy - p.y) <= radius { return true }
            start = end
        }
        return false
    }
}

enum Paper {
    static func textSetter(_ text: String) -> CTFramesetter {
        let font = CTFontCreateWithName("Georgia" as CFString, 17, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): Pigment.graphite.color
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
    static func draw(_ page: Leaf, in ctx: CGContext, draft: Mark? = nil, source: CGPDFPage? = nil) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let size = page.size, rect = CGRect(origin: .zero, size: size)
        ctx.clip(to: rect)
        ctx.setFillColor(CGColor(srgbRed: 0.995, green: 0.984, blue: 0.949, alpha: 1))
        ctx.fill(rect)
        let rule = CGColor(srgbRed: 0.58, green: 0.59, blue: 0.54, alpha: 0.40)
        ctx.setStrokeColor(rule)
        ctx.setFillColor(rule)
        ctx.setLineWidth(0.65)
        if page.stock == .ruled || page.stock == .grid {
            let spacing: CGFloat = page.stock == .grid ? 20 : 28
            for y in stride(from: spacing, to: size.height, by: spacing) {
                ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: size.width, y: y))
            }
            if page.stock == .grid {
                for x in stride(from: spacing, to: size.width, by: spacing) {
                    ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: size.height))
                }
            }
            ctx.strokePath()
        } else if page.stock == .dots {
            for y in stride(from: 20, to: size.height, by: 20) {
                for x in stride(from: 20, to: size.width, by: 20) { ctx.fillEllipse(in: CGRect(x: x, y: y, width: 1.7, height: 1.7)) }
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
                let frame = CTFramesetterCreateFrame(textSetter(block.text), CFRange(), CGPath(rect: box, transform: nil), nil)
                CTFrameDraw(frame, ctx)
            }
            ctx.restoreGState()
        }
        for mark in page.ink ?? [] { draw(mark, in: ctx) }
        if let draft { draw(draft, in: ctx) }
    }

    private static func draw(_ mark: Mark, in ctx: CGContext) {
        guard let first = mark.points.first else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let color = mark.highlighted ? CGColor(srgbRed: 1, green: 0.79, blue: 0.16, alpha: 0.43) : mark.pigment.color
        if mark.highlighted { ctx.setBlendMode(.multiply) }
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(mark.width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if mark.points.count == 1 {
            ctx.fillEllipse(in: CGRect(x: first.x-mark.width/2, y: first.y-mark.width/2, width: mark.width, height: mark.width))
        } else {
            ctx.addLines(between: mark.points)
            ctx.strokePath()
        }
    }
}

struct PagePreview: View {
    let page: Leaf
    var draft: Mark?
    var source: CGPDFPage?
    var body: some View {
        Canvas { canvas, size in
            canvas.withCGContext { ctx in
                ctx.scaleBy(x: size.width/page.size.width, y: size.height/page.size.height)
                Paper.draw(page, in: ctx, draft: draft, source: source)
            }
        }.aspectRatio(page.size, contentMode: .fit)
    }
}
