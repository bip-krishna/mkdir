import Foundation
import Testing
@testable import Folio

struct MathNotesTests {
    @Test(arguments: [
        ("12 × 8 =", "96"), ("10 ÷ 2 + 3 × 4", "17"), ("(6 − 10)^2", "16"),
        ("sqrt(81)", "9"), ("3² + 2³", "17"), ("0.1 + 0.2", "0.3"), ("7 x 8", "56"),
        ("-2^2", "-4"), ("2^3^2", "512"), ("2^-2", "0.25"), ("sqrt(9)^2", "9"), ("2^sqrt(9)", "8")
    ])
    func evaluatesHorizontalArithmetic(expression: String, answer: String) {
        #expect(MathCalculation.result(for: expression) == answer)
    }

    @Test(arguments: ["3 / 0", "sqrt(-1)", "2 +", "x = 5", "12", "2 + 2 = 4", "2 + 3\n8 - 2", "random()"])
    func skipsIncompleteAndUnsupportedInput(expression: String) {
        #expect(MathCalculation.result(for: expression) == nil)
    }

    @Test func disagreementsRequireReviewBeforeInsertion() {
        let inconsistent = MathReading(native: "1 + 1", optical: "7 + 7")
        #expect(inconsistent.input == "7 + 7")
        #expect(inconsistent.needsReview)
        let consistent = MathReading(native: "7+7", optical: "7 + 7")
        #expect(!consistent.needsReview)
    }

    @Test func equalsUsesOnlyTheNearbyHandwritingOnItsLine() throws {
        let seven = [line([(10, 13), (25, 13)]), line([(25, 13), (15, 43)])]
        let plus = [line([(31, 31), (43, 31)]), line([(37, 25), (37, 37)])]
        let one = line([(48, 25), (52, 20), (52, 43)])
        let otherRow = line([(25, 75), (41, 75)])
        let equals = [line([(60, 30), (75, 30)]), line([(61, 35), (74, 35)])]
        let strokes = [otherRow] + seven + plus + [one] + equals
        let row = try #require(MathInkRow.recentEquation(strokes))
        #expect(row.expression.map(\.id) == (seven + plus + [one]).map(\.id))
        #expect(row.hasEquals)
        #expect(MathInkRow.recentEquation(seven + [one] + plus) == nil)
        #expect(row.isPresent(in: strokes))
        #expect(!row.isPresent(in: Array(strokes.dropLast())))
    }

    @Test func keepsTheRightHandSideSeparateForRecognition() throws {
        let left = [line([(20, 25), (30, 42)])]
        let equals = [line([(43, 31), (58, 31)]), line([(43, 36), (58, 36)])]
        let right = [line([(70, 23), (82, 43)]), line([(82, 24), (70, 42)])]
        let marks = left + equals + right
        let equation = try #require(MathInkRow.recentEquation(marks))
        #expect(equation.expression.map(\.id) == left.map(\.id))
        #expect(equation.rightSide.map(\.id) == right.map(\.id))
        #expect(MathInkRow.recentEquation(marks + [line([(75, 80), (88, 101)])]) == nil)
    }

    @Test func raisedDigitsAreSeparatedFromBaselineWriting() throws {
        let base = line([(30, 24), (43, 49), (50, 24)])
        let raised = line([(54, 14), (60, 12), (63, 17), (54, 23), (64, 23)])
        let result = try #require(MathHandwriting.raisedExponent(in: [base, raised]))
        #expect(result.base.map(\.id) == [base.id])
        #expect(result.exponent.map(\.id) == [raised.id])
        let baselineDigit = raised.translated(by: CGSize(width: 0, height: 22))
        #expect(MathHandwriting.raisedExponent(in: [base, baselineDigit]) == nil)
    }

    @Test func equationGroupingIncludesTheRaisedDigitAboveItsBaselineBand() throws {
        let left = line([(150, 249), (160, 273), (174, 248)])
        let topEquals = line([(183, 258), (200, 258)])
        let bottomEquals = line([(183, 267), (200, 267)])
        let topOfT = line([(214, 246), (242, 245)])
        let stem = line([(229, 246), (224, 276)])
        let raised = line([(248, 224), (254, 220), (263, 225), (249, 238), (265, 238)])
        let row = try #require(MathInkRow.recentEquation([left, topEquals, bottomEquals, topOfT, stem, raised]))
        #expect(row.rightSide.map(\.id) == [topOfT.id, stem.id, raised.id])
    }

    @Test func answersAndGraphsArePlacedAsPersistedInk() throws {
        let marks = [line([(540, 100), (558, 120)]), line([(562, 100), (572, 120)])]
        let row = try #require(MathInkRow.selection(marks))
        var leaf = Leaf(ink: marks)
        let right = try #require(leaf.mathAnswer("8", for: row, beside: true))
        #expect(MathInkRow.bounds(of: right).minX > row.bounds.maxX)
        leaf.ink?.append(contentsOf: right)
        let below = try #require(leaf.mathAnswer("= 8", for: row, beside: true))
        #expect(MathInkRow.bounds(of: below).minY > row.bounds.maxY)
        let function = try #require(PageMath("y = x²")?.graph)
        let graph = try #require(leaf.mathGraph(MathPlot(function: function), for: row))
        leaf.ink?.append(contentsOf: graph)
        let reopenedLeaf = try JSONDecoder().decode(Leaf.self, from: JSONEncoder().encode(leaf))
        #expect(reopenedLeaf.allText.isEmpty)
        #expect(reopenedLeaf.ink?.filter { $0.generatedMath == true }.count == right.count + graph.count)
        #expect(graph.contains { ($0.pressures?.count ?? 0) > 10 })
    }

    private func line(_ coordinates: [(CGFloat, CGFloat)]) -> Mark {
        Mark(points: coordinates.map { CGPoint(x: $0.0, y: $0.1) }, pigment: .cobalt, width: 3, highlighted: false)
    }
}
