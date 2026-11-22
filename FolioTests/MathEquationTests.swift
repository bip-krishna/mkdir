import Testing
@testable import Folio

struct MathEquationTests {
    @Test(arguments: [
        ("2x + 3 = 11", "x = 4"),
        ("x² = 9", "x = -3, 3"),
        ("(x - 3)^2 = 0", "x = 3"),
        ("x / 2 = sqrt(9)", "x = 6"),
        ("x = 0", "x = 0"), ("3t+2=14", "t = 4"), ("2θ=6", "θ = 3"), ("2speed = 10", "speed = 5"),
        ("-x^2 = -4", "x = -2, 2"),
        ("(x+1)^2 = 4", "x = -3, 1")
    ])
    func solvesLinearAndQuadraticEquations(input: String, answer: String) {
        #expect(PageMath(input)?.answer == answer)
    }

    @Test func classifiesEquationsAndFunctions() {
        #expect(PageMath("x² = -1")?.message == "No real solution.")
        #expect(PageMath("2x + x = 3x")?.message == "Every real x is a solution.")
        #expect(PageMath("x^3 = 8")?.answer == nil)
        #expect(PageMath("x^3 = 8")?.graph?.usesResidual == true)
        #expect(PageMath("y = sin(x)")?.graph?.usesResidual == false)
        #expect(PageMath("y = 2")?.graph?.usesResidual == false)
        #expect(PageMath("y = y + 2")?.message == "No real solution.")
        #expect(PageMath("h=3t²")?.graph?.argument == "t")
        #expect(PageMath("h=3t²")?.graph?.output == "h")
        #expect(PageMath("f(t)=sin(t)")?.graph?.argument == "t")
        #expect(PageMath("distance=2time")?.graph?.argument == "time")
        #expect(PageMath("v=a+b") == nil)
        #expect(PageMath("y = random()") == nil)
    }

    @Test func plotsCurvesWithGapsAtDiscontinuities() throws {
        let parabola = try #require(PageMath("y = x^2")?.graph)
        let curve = try #require(parabola.samples(in: -10...10).first)
        #expect(curve.contains { abs($0.x - 2) < 0.0001 && abs($0.y - 4) < 0.0001 })
        let reciprocal = try #require(PageMath("y = 1/x")?.graph)
        let segments = reciprocal.samples(in: -10...10)
        #expect(segments.count == 2)
        #expect(segments.first?.allSatisfy { $0.x < 0 && $0.y < 0 } == true)
        #expect(segments.last?.allSatisfy { $0.x > 0 && $0.y > 0 } == true)
    }

    @Test func offersDistinctVariableReadingsForReview() {
        let reading = MathReading(native: "v=t", optical: "u=t", alternatives: ["V = T", "v=θ"])
        #expect(reading.needsReview)
        #expect(reading.alternatives == ["v=t", "v=θ"])
        let recovered = MathReading(native: "?", optical: nil, alternatives: ["h=2t"])
        #expect(recovered.needsReview && recovered.input == "h=2t")
    }
}
