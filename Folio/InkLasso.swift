import PencilKit
import SwiftUI

enum InkSelection {
    static func bounds(of marks: [Mark]) -> CGRect {
        marks.reduce(.null) { $0.union(bounds(of: $1)) }
    }

    private static func bounds(of mark: Mark) -> CGRect {
        if let native = mark.pencilDrawing { return native.bounds }
        let centerline = mark.points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        return centerline.insetBy(dx: -mark.width / 2, dy: -mark.width / 2)
    }

    static func enclosed(_ marks: [Mark], by points: [CGPoint], tapRadius: CGFloat) -> Set<UUID> {
        guard let start = points.first else { return [] }
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        let region = path.boundingBoxOfPath
        if points.count < 3 || max(region.width, region.height) <= tapRadius {
            guard let mark = marks.last(where: { $0.hits(start, tolerance: tapRadius) }) else { return [] }
            return [mark.id]
        }
        // Select handwriting whose centerline lies partly within the loop.
        // Sample long straight segments too, including two-point mouse strokes.
        var ids = Set<UUID>()
        for mark in marks where region.intersects(bounds(of: mark)) {
            if mark.points.contains(where: { path.contains($0, using: .evenOdd) }) {
                ids.insert(mark.id)
                continue
            }
            let loopEdges = zip(points, points.dropFirst() + [start])
            let crosses = zip(mark.points, mark.points.dropFirst()).contains { a, b in
                guard region.intersects(CGRect(origin: a, size: .zero).union(CGRect(origin: b, size: .zero)).insetBy(dx: -0.1, dy: -0.1)) else { return false }
                return loopEdges.contains { c, d in crossesSegment(a, b, c, d) }
            }
            if crosses { ids.insert(mark.id) }
        }
        return ids
    }

    private static func crossesSegment(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        return (side(a, b, c) > 0) != (side(a, b, d) > 0) &&
               (side(c, d, a) > 0) != (side(c, d, b) > 0)
    }

    static func translation(_ proposed: CGSize, for bounds: CGRect, in page: CGSize) -> CGSize {
        func clamp(_ offset: CGFloat, low: CGFloat, high: CGFloat) -> CGFloat {
            min(max(0, high), max(min(0, low), offset))
        }
        return CGSize(width: clamp(proposed.width, low: -bounds.minX, high: page.width - bounds.maxX),
                      height: clamp(proposed.height, low: -bounds.minY, high: page.height - bounds.maxY))
    }
}

struct InkLasso: View {
    let marks: [Mark]
    let pageSize: CGSize
    let scale: CGFloat
    let pencilOnly: Bool
    var freeCanvas = false
    @Binding var selected: Set<UUID>
    let move: (CGSize) -> Void

    @State private var startPoint: CGPoint?
    @State private var trace: [CGPoint] = []
    @State private var translation: CGSize?

    var body: some View {
        let selection = marks.filter { selected.contains($0.id) }
        let bounds = InkSelection.bounds(of: selection).intersection(CGRect(origin: .zero, size: pageSize))
        let touchBounds = bounds.insetBy(dx: -8 / scale, dy: -8 / scale)
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            let style = StrokeStyle(lineWidth: 1.5 / scale, dash: [5 / scale, 4 / scale])
            if let start = trace.first {
                var outline = Path()
                outline.move(to: start)
                outline.addLines(Array(trace.dropFirst()))
                outline.closeSubpath()
                context.fill(outline, with: .color(.accentColor.opacity(0.12)), style: FillStyle(eoFill: true))
                context.stroke(outline, with: .color(.accentColor), style: style)
            } else if !bounds.isNull {
                let offset = translation ?? .zero
                context.translateBy(x: offset.width, y: offset.height)
                if offset != .zero {
                    context.withCGContext { cg in
                        for mark in selection { Paper.draw(mark, in: cg) }
                    }
                }
                context.stroke(Path(roundedRect: touchBounds, cornerRadius: 5 / scale),
                               with: .color(.accentColor), style: style)
            }
        }
        .contentShape(Rectangle())
        .overlay {
            InkInput(pencilOnly: pencilOnly, move: { samples in
                for sample in samples {
                    let point = sample.pagePoint(scale: 1 / scale)
                    let start = startPoint ?? point
                    if startPoint == nil { startPoint = start }
                    if touchBounds.contains(start) {
                        let proposed = CGSize(width: point.x - start.x, height: point.y - start.y)
                        translation = freeCanvas ? proposed : InkSelection.translation(proposed, for: bounds, in: pageSize)
                    } else if let last = trace.last {
                        if hypot(point.x - last.x, point.y - last.y) * scale >= 2 { trace.append(point) }
                    } else {
                        trace = [start]
                    }
                }
            }, finish: { accepted in
                if accepted {
                    if let translation { move(translation) }
                    else { selected = InkSelection.enclosed(marks, by: trace, tapRadius: 8 / scale) }
                }
                translation = nil
                startPoint = nil
                trace = []
            })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Select handwriting on page")
        .accessibilityIdentifier("lassoCanvas")
        .accessibilityAction(named: "Select all handwriting") { selected = Set(marks.map(\.id)) }
    }
}
