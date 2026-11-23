import CoreGraphics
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

    @Test(arguments: [
        ("v = t²", 2.0, 4.0), ("y = exp(x)", 0.0, 1.0), ("y = log10(x)", 10.0, 1.0),
        ("y = ln(x)", 1.0, 0.0), ("y = cbrt(x)", -8.0, -2.0), ("y = acos(x)", 0.0, Double.pi / 2),
        ("y = sinh(x)", 0.0, 0.0), ("y = log2(x)", 8.0, 3.0)
    ])
    func evaluatesGraphFunctions(input: String, x: Double, expected: Double) throws {
        let function = try #require(PageMath(input)?.graph)
        let curve = function.samples(in: (x - 1)...(x + 1), output: -10...10).flatMap { $0 }
        #expect(curve.contains { abs($0.x - x) < 0.0001 && abs($0.y - expected) < 0.0001 })
    }

    @Test func clipsSteepCurvesAndKeepsGapsBetweenBranches() throws {
        let steep = try #require(PageMath("y = 1000x")?.graph)
        let segment = try #require(steep.samples(in: -10...10).first)
        #expect(segment.first?.y == -10)
        #expect(segment.last?.y == 10)

        let tangent = try #require(PageMath("y = tan(x)")?.graph)
        let branches = tangent.samples(in: -5...5, output: -6...6)
        #expect(branches.count == 5)
        #expect(branches.allSatisfy { branch in branch.last!.x - branch.first!.x < Double.pi })

        let sideways = try #require(PageMath("x = y²")?.graph)
        #expect(sideways.horizontalLabel == "x" && sideways.verticalLabel == "y")
        #expect(sideways.samples(in: -10...10).flatMap { $0 }.contains { abs($0.x - 4) < 0.0001 && abs($0.y + 2) < 0.0001 })

        let shifted = try #require(PageMath("y = x² + 100")?.graph)
        let fitted = MathPlot.fitting(shifted, preferred: 10)
        #expect(fitted.limit == 200 && !fitted.segments.isEmpty)
        #expect(PageMath("x = log10(100)")?.answer == "x = 2")
    }

    @Test func graphPinchKeepsTheValueUnderAnOffCenterAnchor() {
        let start = PlotViewport(limit: 10, center: CGPoint(x: -2, y: 4))
        let anchor = CGPoint(x: 0.27, y: -0.63)
        let next = start.magnified(by: 1.37, at: anchor)
        #expect(abs(next.limit - 10 / 1.37) < 0.0001)
        let oldX = start.center.x + anchor.x * CGFloat(start.limit)
        let oldY = start.center.y + anchor.y * CGFloat(start.limit)
        let newX = next.center.x + anchor.x * CGFloat(next.limit)
        let newY = next.center.y + anchor.y * CGFloat(next.limit)
        #expect(abs(newX - oldX) < 0.0001)
        #expect(abs(newY - oldY) < 0.0001)
        #expect(PlotScale.step(from: next.limit, closer: false) == next.limit * 1.25)
    }

    @Test func offersDistinctVariableReadingsForReview() {
        let reading = MathReading(native: "v=t", optical: "u=t", alternatives: ["V = T", "v=θ"])
        #expect(reading.needsReview)
        #expect(reading.alternatives == ["v=t", "v=θ"])
        let recovered = MathReading(native: "?", optical: nil, alternatives: ["h=2t"])
        #expect(recovered.needsReview && recovered.input == "h=2t")
    }
}
