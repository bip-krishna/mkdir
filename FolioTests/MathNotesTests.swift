import Foundation
import Testing
@testable import Folio

struct MathNotesTests {
    @Test(arguments: [
        ("12 × 8 =", "96"), ("10 ÷ 2 + 3 × 4", "17"), ("(6 − 10)^2", "16"),
        ("sqrt(81)", "9"), ("3² + 2³", "17"), ("0.1 + 0.2", "0.3"), ("7 x 8", "56")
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
        let row = try #require(MathInkRow.endingInEquals(strokes))
        #expect(row.expression.map(\.id) == (seven + plus + [one]).map(\.id))
        #expect(row.hasEquals)
        #expect(MathInkRow.endingInEquals(seven + [one] + plus) == nil)
        #expect(row.isPresent(in: strokes))
        #expect(!row.isPresent(in: Array(strokes.dropLast())))
    }

    @Test func answerFitsBesideTheExpressionOrBelowIt() throws {
        let marks = [line([(540, 100), (558, 120)]), line([(562, 100), (572, 120)])]
        let row = try #require(MathInkRow.selection(marks))
        var leaf = Leaf()
        let right = try #require(leaf.mathAnswer("8", for: row, afterEquals: true))
        #expect(right.origin.x > row.bounds.maxX)
        #expect(right.text == "8")
        leaf.setText(right)
        let below = try #require(leaf.mathAnswer("8", for: row, afterEquals: false))
        #expect(below.origin.y > row.bounds.maxY)
        #expect(below.text == "= 8")
    }

    private func line(_ coordinates: [(CGFloat, CGFloat)]) -> Mark {
        Mark(points: coordinates.map { CGPoint(x: $0.0, y: $0.1) }, pigment: .cobalt, width: 3, highlighted: false)
    }
}
