import Foundation

/// A gesture keeps its starting graph, even if PencilKit commits another stroke meanwhile.
struct NotebookPlot {
    let pageID: UUID
    let linkID: UUID
    let revision: UUID
    let range: Double
    let center: CGPoint
    let bounds: CGRect
    private let function: MathFunction
    private let original: [Mark]
    private let pageSize: CGSize
    private let dark: Bool

    init?(_ link: LiveMathLink, on page: Leaf) {
        guard link.state == .current, let output = link.graph, !output.ids.isEmpty,
              let function = PageMath(link.expression)?.graph else { return nil }
        let marks = (page.ink ?? []).filter { output.ids.contains($0.id) }
        guard marks.count == output.ids.count else { return nil }
        pageID = page.id
        linkID = link.id
        revision = link.revision
        range = link.plotLimit
        center = link.plotCenter ?? .zero
        bounds = output.bounds
        original = marks
        self.function = function
        pageSize = page.size
        dark = page.stock == .midnight && page.pdfPage == nil
    }

    func transform(translation: CGSize, magnification: CGFloat) -> PlotChange {
        let limit = min(1000, max(0.25, range / max(0.001, magnification)))
        return change(translation: translation, limit: limit, center: center)
    }

    func change(translation: CGSize, limit: Double, center: CGPoint) -> PlotChange {
        let strokes = limit == range && center == self.center ? original : MathPlot(function: function, limit: limit, center: center)
            .strokes(side: Leaf.plotSide(on: pageSize), dark: dark)
        let target = CGPoint(x: bounds.minX + translation.width, y: bounds.minY + translation.height)
        let placed = Self.place(strokes, at: target, on: pageSize)
        return PlotChange(pageID: pageID, linkID: linkID, revision: revision, range: limit, center: center, strokes: placed)
    }

    static func place(_ strokes: [Mark], at target: CGPoint, on page: CGSize) -> [Mark] {
        let bounds = MathInkRow.bounds(of: strokes)
        guard !bounds.isNull else { return [] }
        let x = max(4, min(target.x, page.width - bounds.width - 4))
        let y = max(4, min(target.y, page.height - bounds.height - 4))
        let offset = CGSize(width: x - bounds.minX, height: y - bounds.minY)
        return offset == .zero ? strokes : strokes.map { $0.translated(by: offset) }
    }
}

struct PlotChange {
    let pageID: UUID
    let linkID: UUID
    let revision: UUID
    let range: Double
    let center: CGPoint
    let strokes: [Mark]

    func apply(to page: inout Leaf) -> Bool {
        guard page.id == pageID, var link = page.mathLinks?.first(where: { $0.id == linkID }),
              link.state == .current, link.revision == revision, let old = link.graph,
              var ink = page.ink, let start = ink.firstIndex(where: { old.ids.contains($0.id) })
        else { return false }
        // Keep annotations above the graph, including ones added while it was moving.
        ink.removeAll { old.ids.contains($0.id) }
        ink.insert(contentsOf: strokes, at: start)
        page.ink = ink
        link.graph = .init(strokes)
        link.plotLimit = range
        link.plotCenter = center == .zero ? nil : center
        link.revision = UUID()
        page.saveLink(link)
        return true
    }
}
