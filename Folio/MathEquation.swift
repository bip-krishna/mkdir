import Expression
import Foundation

struct PageMath {
    let answer: String?
    let message: String?
    let graph: MathFunction?
    let isEquation: Bool

    init?(_ input: String) {
        if let result = MathCalculation.result(for: input) {
            self.init(answer: result, graph: nil, isEquation: false)
            return
        }
        guard input.count <= 120 else { return nil }
        let sides = MathCalculation.normalized(input.lowercased()).components(separatedBy: "=")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty else { return nil }
        // An explicit function signature also specifies the axis for a constant function.
        for (signature, body) in [(sides[0], sides[1]), (sides[1], sides[0])] {
            if let match = signature.wholeMatch(of: /([\p{L}]+)\s*\(\s*([\p{L}]+)\s*\)/),
               !Self.functions.contains(String(match.1)), let expression = Self.algebra(body) {
                let name = String(match.1), argument = String(match.2)
                guard name != argument, argument != "pi", !Self.functions.contains(argument),
                      let graph = MathFunction(expression: expression, output: name, argument: argument,
                                               title: signature + " = " + body, usesResidual: false) else { return nil }
                self.init(answer: nil, graph: graph, isEquation: true)
                return
            }
        }

        guard let left = Self.algebra(sides[0]), let right = Self.algebra(sides[1]) else { return nil }
        // Keep y as the ordinate for the familiar x = y and y = constant cases.
        let pairs = right == "y" ? [(right, left), (left, right)] : [(left, right), (right, left)]
        for (output, formula) in pairs where Self.isName(output) {
            if let graph = MathFunction(expression: formula, output: output, title: output + " = " + formula, usesResidual: false),
               graph.argument != output, graph.hasVariable || output == "y" {
                self.init(answer: nil, graph: graph, isEquation: true)
                return
            }
        }
        let residual = "(\(left)) - (\(right))"
        guard let graph = MathFunction(expression: residual, output: "residual", title: residual, usesResidual: true),
              graph.hasVariable else { return nil }
        guard let solution = Quadratic.evaluate(graph.expression, variable: graph.argument)?.solutions(for: graph.argument) else {
            self.init(answer: nil, message: "Find approximate solutions where the curve crosses or touches the horizontal axis.",
                      graph: graph, isEquation: true)
            return
        }
        self.init(answer: solution.answer, message: solution.message, graph: graph, isEquation: true)
    }

    private init(answer: String?, message: String? = nil, graph: MathFunction?, isEquation: Bool) {
        self.answer = answer
        self.message = message
        self.graph = graph
        self.isEquation = isEquation
    }

    private static let functions: Set<String> = ["sqrt", "abs", "sin", "cos", "tan", "log", "log10", "exp", "pow"]

    fileprivate static func isName(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isLetter) && text != "pi" && !functions.contains(text)
    }

    private static func algebra(_ input: String) -> String? {
        guard input.range(of: #"^[\p{L}0-9.,+*/^() -]+\z"#, options: .regularExpression) != nil else { return nil }
        // Insert omitted multiplication without changing a function call or a named variable.
        let tokens = input.matches(of: /log10|[\p{L}]+|[0-9.]+|[^\s]/).map { String($0.output) }
        var result = ""
        var previous = ""
        for token in tokens {
            let beforeValue = previous.last?.isNumber == true || previous == ")" || isName(previous) || previous == "pi"
            let nextValue = token.first?.isLetter == true || token == "("
            if beforeValue && nextValue && !functions.contains(previous) {
                // A multi-letter call must name a supported function.
                if token == "(", isName(previous), previous.count > 1 { return nil }
                result += "*"
            }
            result += token
            previous = token
        }
        return result
    }
}

struct MathFunction {
    let expression: ParsedExpression
    let title: String
    let usesResidual: Bool
    let argument: String
    let output: String

    var hasVariable: Bool { expression.symbols.contains(.variable(argument)) }

    init?(expression: String, output: String, argument specified: String? = nil, title: String, usesResidual: Bool) {
        guard let conventional = MathCalculation.expandingPowers(expression) else { return nil }
        let parsed = NumericExpression.parse(conventional, usingCache: false)
        let variables = parsed.symbols.compactMap { symbol -> String? in
            if case let .variable(name) = symbol, name != "pi" { return name }
            return nil
        }
        guard parsed.error == nil, variables.count <= 1,
              specified == nil || variables.first == nil || variables.first == specified,
              parsed.symbols.allSatisfy(Self.isSupported) else { return nil }
        self.argument = specified ?? variables.first ?? "x"
        self.output = usesResidual ? (self.argument == "y" ? "r" : "y") : output
        self.expression = parsed
        self.title = usesResidual ? self.output + " = " + title : title
        self.usesResidual = usesResidual
    }

    func samples(in range: ClosedRange<Double>, output: ClosedRange<Double>? = nil) -> [[CGPoint]] {
        let visible = output ?? range
        let step = (range.upperBound - range.lowerBound) / 240
        var x = range.lowerBound
        let function = NumericExpression(expression, symbols: [.variable(argument): { _ in x }])
        var segments = [[CGPoint]]()
        var segment = [CGPoint]()
        for column in 0...240 {
            x = range.lowerBound + Double(column) * step
            if let y = try? function.evaluate(), y.isFinite, visible.contains(y) {
                // A pole sampled on either side can look like a line across the graph.
                if let last = segment.last, abs(y - last.y) > (visible.upperBound - visible.lowerBound) / 2 {
                    if segment.count > 1 { segments.append(segment) }
                    segment = []
                }
                segment.append(CGPoint(x: x, y: y))
            } else if !segment.isEmpty {
                if segment.count > 1 { segments.append(segment) }
                segment = []
            }
        }
        if segment.count > 1 { segments.append(segment) }
        return segments
    }

    private static func isSupported(_ symbol: NumericExpression.Symbol) -> Bool {
        switch symbol {
        case .variable(let name): name == "pi" || PageMath.isName(name)
        case .infix(let name): ["+", "-", "*", "/"].contains(name)
        case .prefix(let name): ["+", "-"].contains(name)
        case .function(let name, let arity):
            (["sqrt", "abs", "sin", "cos", "tan", "log", "log10", "exp"].contains(name) && arity == .exactly(1)) ||
                (name == "pow" && arity == .exactly(2))
        default: false
        }
    }
}

private struct Quadratic {
    var a: Double = 0
    var b: Double = 0
    var c: Double = 0

    private enum Unsupported: Error { case expression }

    static func evaluate(_ input: ParsedExpression, variable: String) -> Self? {
        let expression = AnyExpression(input, options: .pureSymbols, constants: [variable: Self(b: 1)], symbols: [
            .infix("+"): combine { $0.adding($1) },
            .infix("-"): combine { $0.adding($1.scaled(by: -1)) },
            .prefix("-"): { try polynomial($0[0]).scaled(by: -1) },
            .prefix("+"): { try polynomial($0[0]) },
            .infix("*"): combine { try $0.multiplied(by: $1) },
            .infix("/"): combine { lhs, rhs in
                guard rhs.a == 0, rhs.b == 0, rhs.c != 0 else { throw Unsupported.expression }
                return lhs.scaled(by: 1 / rhs.c)
            },
            .function("pow", arity: .exactly(2)): combine(power),
            .function("sqrt", arity: .exactly(1)): constant(sqrt),
            .function("abs", arity: .exactly(1)): constant(abs),
            .function("sin", arity: .exactly(1)): constant(sin),
            .function("cos", arity: .exactly(1)): constant(cos),
            .function("tan", arity: .exactly(1)): constant(tan),
            .function("log", arity: .exactly(1)): constant(log),
            .function("log10", arity: .exactly(1)): constant(log10),
            .function("exp", arity: .exactly(1)): constant(exp)
        ])
        guard let value: Any = try? expression.evaluate(),
              let result = try? polynomial(value),
              [result.a, result.b, result.c].allSatisfy(\.isFinite) else { return nil }
        return result
    }

    func solutions(for variable: String) -> (answer: String?, message: String?) {
        let scale = max(abs(a), abs(b), abs(c))
        guard scale != 0 else { return (nil, "Every real \(variable) is a solution.") }
        let a = a / scale, b = b / scale, c = c / scale
        var roots: [Double]
        if a == 0 {
            guard b != 0 else { return (nil, "No real solution.") }
            roots = [-c / b]
        } else {
            let discriminant = b * b - 4 * a * c
            let uncertainty = 8 * Double.ulpOfOne * (b * b + abs(4 * a * c))
            guard discriminant >= -uncertainty else { return (nil, "No real solution.") }
            if abs(discriminant) <= uncertainty {
                roots = [-b / (2 * a)]
            } else {
                let q = -0.5 * (b + copysign(sqrt(discriminant), b))
                roots = [q / a, c / q].sorted()
            }
        }
        guard roots.allSatisfy(\.isFinite) else { return (nil, "The solution is outside the supported number range.") }
        let formatted = roots.map(MathCalculation.format)
        return (variable + " = " + formatted.joined(separator: ", "), nil)
    }

    private static func polynomial(_ number: Any) throws -> Self {
        if let value = number as? Self { return value }
        if let value = number as? Double, value.isFinite { return Self(c: value) }
        throw Unsupported.expression
    }

    private static func combine(_ work: @escaping (Self, Self) throws -> Self) -> AnyExpression.SymbolEvaluator {
        { try work(polynomial($0[0]), polynomial($0[1])) }
    }

    private static func constant(_ work: @escaping (Double) -> Double) -> AnyExpression.SymbolEvaluator {
        { arguments in
            let value = try polynomial(arguments[0])
            guard value.a == 0, value.b == 0 else { throw Unsupported.expression }
            return Self(c: work(value.c))
        }
    }

    private static func power(_ lhs: Self, _ rhs: Self) throws -> Self {
        guard rhs.a == 0, rhs.b == 0 else { throw Unsupported.expression }
        if lhs.a == 0, lhs.b == 0 { return Self(c: pow(lhs.c, rhs.c)) }
        switch rhs.c {
        case 0: return Self(c: 1)
        case 1: return lhs
        case 2: return try lhs.multiplied(by: lhs)
        default: throw Unsupported.expression
        }
    }

    private func adding(_ other: Self) -> Self {
        Self(a: a + other.a, b: b + other.b, c: c + other.c)
    }

    private func scaled(by factor: Double) -> Self {
        Self(a: a * factor, b: b * factor, c: c * factor)
    }

    private func multiplied(by other: Self) throws -> Self {
        guard a * other.a == 0, a * other.b + b * other.a == 0 else { throw Unsupported.expression }
        return Self(a: a * other.c + b * other.b + c * other.a,
                    b: b * other.c + c * other.b, c: c * other.c)
    }
}
