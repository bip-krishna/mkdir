import Foundation

/// Ink stays ordinary editable page ink. Only accepted outputs get a dependency.
struct LiveMathLink: Identifiable, Codable, Sendable {
    var id = UUID()
    var revision = UUID()
    var source: Set<UUID>
    var bounds: CGRect
    var expression: String
    var recognitionAlternatives: [String]?
    var answer: Output?
    var graph: Output?
    var plotLimit = 10.0
    var state: State = .current

    enum State: String, Codable { case current, pending, review }

    struct Output: Codable {
        var ids: Set<UUID>
        var bounds: CGRect

        init(_ marks: [Mark]) {
            ids = Set(marks.map(\.id))
            bounds = MathInkRow.bounds(of: marks)
        }
    }

    init(row: MathInkRow, expression: String) {
        source = Set(row.source.map(\.id))
        bounds = row.bounds
        self.expression = expression
    }

    func row(in page: Leaf) -> MathInkRow? {
        MathInkRow.selection((page.ink ?? []).filter { source.contains($0.id) })
    }

    // Compare the new stroke to the equation, never to its generated answer or graph.
    func distance(to mark: Mark) -> CGFloat? {
        let box = MathInkRow.bounds(of: [mark])
        let height = min(44, max(12, bounds.height))
        guard box.width <= 200, box.height <= max(50, 1.8 * height),
              abs(box.midY - bounds.midY) <= max(10, 0.68 * height),
              box.maxX >= bounds.minX - height, box.minX <= bounds.maxX + height else { return nil }
        let gap = max(0, bounds.minX - box.maxX, box.minX - bounds.maxX)
        return gap + abs(bounds.midY - box.midY)
    }
}

extension Leaf {
    func link(for row: MathInkRow) -> LiveMathLink? {
        let ids = Set(row.source.map(\.id))
        return mathLinks?.first { $0.source == ids }
    }

    mutating func saveLink(_ link: LiveMathLink) {
        var links = mathLinks ?? []
        if let index = links.firstIndex(where: { $0.id == link.id }) {
            links[index] = link
        } else {
            links.append(link)
        }
        mathLinks = links
    }

    /// Called only for user pen, eraser and lasso edits. A generated refresh never feeds itself.
    mutating func trackMathEdit(from old: Leaf) {
        guard var links = mathLinks, !links.isEmpty else { return }
        let before = Dictionary((old.ink ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let marks = ink ?? []
        let after = Set(marks.map(\.id))
        var changed = Set(before.keys).subtracting(after)
        var additions: [Int: [Mark]] = [:]
        for mark in marks {
            if let original = before[mark.id] {
                if original.points != mark.points { changed.insert(mark.id) }
            } else if !mark.highlighted && mark.generatedMath != true {
                let nearest = links.indices.compactMap { index in
                    links[index].distance(to: mark).map { (index, $0) }
                }.min { $0.1 < $1.1 }
                if let nearest { additions[nearest.0, default: []].append(mark) }
            }
        }
        var obsolete = Set<UUID>()
        for i in links.indices {
            var link = links[i]
            // An explicit edit to generated ink makes that output ordinary handwriting.
            if let output = link.answer, !changed.isDisjoint(with: output.ids) { link.answer = nil }
            if let output = link.graph, !changed.isDisjoint(with: output.ids) { link.graph = nil }
            if !changed.isDisjoint(with: link.source) || additions[i] != nil {
                let retained = link.source.intersection(after)
                let added = Set((additions[i] ?? []).map(\.id))
                link.source = retained.union(added)
                let current = marks.filter { link.source.contains($0.id) }
                if !current.isEmpty {
                    let area = MathInkRow.bounds(of: current)
                    // Preserve the erased glyph's space during a rewrite, including an entire row.
                    if changed.isDisjoint(with: retained) {
                        link.bounds = link.bounds.union(area)
                    } else {
                        link.bounds = area
                    }
                }
                if let ids = link.answer?.ids { obsolete.formUnion(ids); link.answer?.ids = [] }
                if let ids = link.graph?.ids { obsolete.formUnion(ids); link.graph?.ids = [] }
                link.state = link.row(in: self) == nil ? .review : .pending
                link.revision = UUID()
            }
            links[i] = link
        }
        if !obsolete.isEmpty { ink?.removeAll { obsolete.contains($0.id) } }
        mathLinks = links.filter { $0.answer != nil || $0.graph != nil }
    }

    mutating func setPlotLimit(_ limit: Double, for id: UUID, revision: UUID) -> Bool {
        guard PlotScale.levels.contains(limit),
              var link = mathLinks?.first(where: { $0.id == id && $0.revision == revision && $0.state == .current }),
              let old = link.graph, !old.ids.isEmpty, let row = link.row(in: self),
              let function = PageMath(link.expression)?.graph else { return false }
        if limit == link.plotLimit { return true }
        var page = self
        page.ink?.removeAll { old.ids.contains($0.id) }
        guard let strokes = page.mathGraph(MathPlot(function: function, limit: limit), for: row, previousBounds: old.bounds)
        else { return false }
        page.ink = (page.ink ?? []) + strokes
        link.graph = .init(strokes)
        link.plotLimit = limit
        link.revision = UUID()
        page.saveLink(link)
        self = page
        return true
    }

    /// Both outputs are replaced in a single page write, without altering unrelated ink.
    mutating func refreshMath(id: UUID, revision: UUID, reading: MathReading) {
        guard var link = mathLinks?.first(where: { $0.id == id && $0.revision == revision }),
              let row = link.row(in: self) else { return }
        let owned = (link.answer?.ids ?? []).union(link.graph?.ids ?? [])
        ink?.removeAll { owned.contains($0.id) }
        link.answer?.ids = []
        link.graph?.ids = []
        link.expression = reading.input
        link.recognitionAlternatives = reading.needsReview && !reading.alternatives.isEmpty ? reading.alternatives : nil
        link.state = .review
        if !reading.needsReview, let math = PageMath(reading.input) {
            var placed = true
            if let old = link.answer, let answer = math.answer {
                let hasEquals = (row.hasEquals && row.rightSide.isEmpty) || reading.input.trimmingCharacters(in: .whitespaces).hasSuffix("=")
                let text = math.isEquation || hasEquals ? answer : "= " + answer
                if let marks = mathAnswer(text, for: row, beside: !math.isEquation, previousBounds: old.bounds) {
                    ink = (ink ?? []) + marks
                    link.answer = .init(marks)
                } else { placed = false }
            }
            if let old = link.graph, let function = math.graph {
                let plot = MathPlot(function: function, limit: link.plotLimit)
                if let marks = mathGraph(plot, for: row, previousBounds: old.bounds) {
                    ink = (ink ?? []) + marks
                    link.graph = .init(marks)
                } else { placed = false }
            }
            if placed, !(link.answer?.ids.isEmpty ?? true) || !(link.graph?.ids.isEmpty ?? true) {
                link.state = .current
                link.bounds = row.bounds
            }
        }
        saveLink(link)
    }
}

extension Leaf {
    /// Beta 3 stored generated paths but no source IDs. Recover a link only
    /// when replaying an insertion reproduces the saved ink at the same location.
    @concurrent func recoverLegacyMath(read: @Sendable (MathInkRow) async -> MathReading = MathHandwriting.read) async -> [LiveMathLink] {
        guard mathLinks == nil, let marks = ink, marks.contains(where: { $0.generatedMath == true }) else { return [] }
        var replay = self
        replay.ink = []
        var index = 0
        var lastRow: MathInkRow?
        var recognized: String?
        while index < marks.count && !Task.isCancelled {
            let mark = marks[index]
            if mark.generatedMath != true {
                replay.ink?.append(mark)
                lastRow = nil
                recognized = nil
                index += 1
                continue
            }
            if lastRow == nil, let row = MathInkRow.recentEquation(replay.ink ?? []) {
                lastRow = row
                let reading = await read(row)
                recognized = reading.needsReview ? nil : reading.input
            }
            if let row = lastRow, let input = recognized, let math = PageMath(input) {
                func match(_ candidate: [Mark]?) -> [Mark]? {
                    guard let candidate, !candidate.isEmpty, candidate.count <= marks.count - index else { return nil }
                    let actual = marks[index..<(index + candidate.count)]
                    guard zip(actual, candidate).allSatisfy({ a, b in
                        a.generatedMath == true && a.pigment == b.pigment && a.points == b.points && a.width == b.width
                    }) else { return nil }
                    return Array(actual)
                }
                var link = replay.link(for: row) ?? LiveMathLink(row: row, expression: input)
                var matched: [Mark]?
                if link.answer == nil, let answer = math.answer {
                    let followsEquals = row.hasEquals && row.rightSide.isEmpty
                    let text = math.isEquation || followsEquals ? answer : "= " + answer
                    matched = match(replay.mathAnswer(text, for: row, beside: !math.isEquation))
                    if let matched { link.answer = .init(matched) }
                }
                if matched == nil, link.graph == nil, let function = math.graph {
                    for limit in [10.0, 5.0, 20.0] {
                        if let plot = match(replay.mathGraph(MathPlot(function: function, limit: limit), for: row, legacyStyle: true)) {
                            matched = plot
                            link.graph = .init(plot)
                            link.plotLimit = limit
                            break
                        }
                    }
                }
                if let matched {
                    replay.saveLink(link)
                    replay.ink?.append(contentsOf: matched)
                    index += matched.count
                    continue
                }
            }
            repeat {
                replay.ink?.append(marks[index])
                index += 1
            } while index < marks.count && marks[index].generatedMath == true
        }
        return replay.mathLinks ?? []
    }
}
