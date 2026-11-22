import Foundation
import Testing
@testable import Folio

struct LiveMathTests {
    func line(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> Mark {
        Mark(points: [CGPoint(x: x, y: y), CGPoint(x: x + dx, y: y + dy)], pigment: .cobalt, width: 2, highlighted: false)
    }

    @Test func reopensAndReplacesBothOutputsFromOneRevision() throws {
        let variable = line(50, 75, 15, 20)
        let plus = line(79, 85, 10, 0)
        let digit = line(103, 76, 0, 20)
        let source = [variable, plus, digit]
        let row = try #require(MathInkRow.selection(source))
        var link = LiveMathLink(row: row, expression: "x+1=3")
        let math = try #require(PageMath(link.expression))
        var page = Leaf(ink: source)
        let answer = try #require(page.mathAnswer("x = 2", for: row, beside: false))
        page.ink?.append(contentsOf: answer)
        let function = try #require(math.graph)
        let graph = try #require(page.mathGraph(MathPlot(function: function, limit: 5), for: row))
        page.ink?.append(contentsOf: graph)
        link.answer = .init(answer)
        link.graph = .init(graph)
        link.plotLimit = 5
        page.saveLink(link)
        let saved = try JSONDecoder().decode(Leaf.self, from: JSONEncoder().encode(page))
        page.ink?.removeAll { $0.id == digit.id }
        page.trackMathEdit(from: saved)
        let erased = page
        let newDigit = line(105, 75, 6, 18)
        page.ink?.append(newDigit)
        page.trackMathEdit(from: erased)
        let pending = try #require(page.mathLinks?.first)
        #expect(pending.source.contains(newDigit.id))
        #expect(!pending.source.contains(digit.id))
        #expect(page.ink?.count == source.count)
        page.refreshMath(id: link.id, revision: link.revision, reading: .init(native: "x+1=3", optical: nil))
        #expect(page.mathLinks?.first?.state == .pending)
        page.refreshMath(id: link.id, revision: pending.revision, reading: .init(native: "x+2=3", optical: nil))
        let fresh = try #require(page.mathLinks?.first)
        #expect(fresh.state == .current)
        #expect(fresh.expression == "x+2=3" && fresh.plotLimit == 5)
        #expect(fresh.graph?.bounds == link.graph?.bounds)
        #expect(fresh.answer?.ids.isEmpty == false && fresh.graph?.ids.isEmpty == false)
        #expect(Set(page.ink!.map(\.id)).isDisjoint(with: Set((answer + graph).map(\.id))))
        let untouched = page
        page.ink?.append(line(50, 245, 10, 8))
        page.trackMathEdit(from: untouched)
        #expect(page.mathLinks?.first?.revision == fresh.revision)
    }
}
