import Expression
import Foundation

private enum PlotFunctions {
    static let unary: [String: @Sendable (Double) -> Double] = [
        "sqrt": sqrt, "cbrt": cbrt, "abs": abs, "sin": sin, "cos": cos, "tan": tan,
        "asin": asin, "acos": acos, "atan": atan, "sinh": sinh, "cosh": cosh, "tanh": tanh,
        "log": log, "ln": log, "log2": log2, "log10": log10, "exp": exp
    ]
    static let names = Set(unary.keys).union(["pow"])

    static var numericSymbols: [NumericExpression.Symbol: NumericExpression.SymbolEvaluator] {
        Dictionary(uniqueKeysWithValues: unary.map { name, evaluate in
            (.function(name, arity: .exactly(1)), { evaluate($0[0]) })
        })
    }
}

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
               !PlotFunctions.names.contains(String(match.1)), let expression = Self.algebra(body) {
                let name = String(match.1), argument = String(match.2)
                guard name != argument, argument != "pi", !PlotFunctions.names.contains(argument),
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

    fileprivate static func isName(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isLetter) && text != "pi" && !PlotFunctions.names.contains(text)
    }

    private static func algebra(_ input: String) -> String? {
        guard input.range(of: #"^[\p{L}0-9.,+*/^() -]+\z"#, options: .regularExpression) != nil else { return nil }
        // Insert omitted multiplication without changing a function call or a named variable.
        let tokens = input.matches(of: /log10|log2|[\p{L}]+|[0-9.]+|[^\s]/).map { String($0.output) }
        var result = ""
        var previous = ""
        for token in tokens {
            let beforeValue = previous.last?.isNumber == true || previous == ")" || isName(previous) || previous == "pi"
            let nextValue = token.first?.isLetter == true || token == "("
            if beforeValue && nextValue && !PlotFunctions.names.contains(previous) {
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

    var swapsAxes: Bool { output == "x" && argument == "y" && !usesResidual }
    var horizontalLabel: String { swapsAxes ? output : argument }
    var verticalLabel: String { swapsAxes ? argument : output }

    func samples(in horizontal: ClosedRange<Double>, output vertical: ClosedRange<Double>? = nil,
                 legacy: Bool = false) -> [[CGPoint]] {
        let vertical = vertical ?? horizontal
        let domain = swapsAxes && !legacy ? vertical : horizontal
        let visible = swapsAxes && !legacy ? horizontal : vertical
        var input = domain.lowerBound
        var symbols = PlotFunctions.numericSymbols
        if legacy {
            // Beta 3 used the built-in symbols only. Its saved ink must replay exactly.
            symbols = [:]
        }
        symbols[.variable(argument)] = { _ in input }
        let function = NumericExpression(expression, symbols: symbols)
        func value(at x: Double) -> CGPoint? {
            input = x
            guard let y = try? function.evaluate(), y.isFinite else { return nil }
            return CGPoint(x: x, y: y)
        }
        let span = visible.upperBound - visible.lowerBound
        let columns = legacy ? 240 : 360
        let step = (domain.upperBound - domain.lowerBound) / Double(columns)
        var segments = [[CGPoint]]()
        var segment = [CGPoint]()
        var previous: CGPoint?
        func endSegment() {
            if segment.count > 1 { segments.append(segment) }
            segment.removeAll(keepingCapacity: true)
        }
        func intersection(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let edge = min(visible.upperBound, max(visible.lowerBound, a.y))
            return CGPoint(x: a.x + (b.x - a.x) * ((edge - a.y) / (b.y - a.y)), y: edge)
        }
        for column in 0...columns {
            guard let point = value(at: domain.lowerBound + Double(column) * step) else {
                endSegment()
                previous = nil
                continue
            }
            if legacy {
                if visible.contains(point.y) {
                    if let last = segment.last, abs(point.y - last.y) > span / 2 { endSegment() }
                    segment.append(point)
                } else { endSegment() }
                continue
            }
            defer { previous = point }
            if let previous, abs(point.y - previous.y) > span / 2 {
                let middle = value(at: (previous.x + point.x) / 2)
                let average = previous.y / 2 + point.y / 2
                if middle.map({ abs($0.y - average) > span / 4 }) ?? true {
                    endSegment()
                    if visible.contains(point.y) { segment.append(point) }
                    continue
                }
            }
            if visible.contains(point.y) {
                if let previous, !visible.contains(previous.y) {
                    let entry = intersection(previous, point)
                    if entry != point { segment.append(entry) }
                }
                segment.append(point)
            } else if let previous, visible.contains(previous.y) {
                let exit = intersection(point, previous)
                if exit != segment.last { segment.append(exit) }
                endSegment()
            } else if let previous, (previous.y < visible.lowerBound && point.y > visible.upperBound)
                                  || (point.y < visible.lowerBound && previous.y > visible.upperBound) {
                segments.append([intersection(previous, point), intersection(point, previous)])
            }
        }
        endSegment()
        return swapsAxes && !legacy ? segments.map { $0.map { CGPoint(x: $0.y, y: $0.x) } } : segments
    }

    private static func isSupported(_ symbol: NumericExpression.Symbol) -> Bool {
        switch symbol {
        case .variable(let name): name == "pi" || PageMath.isName(name)
        case .infix(let name): ["+", "-", "*", "/"].contains(name)
        case .prefix(let name): ["+", "-"].contains(name)
        case .function(let name, let arity):
            (PlotFunctions.unary[name] != nil && arity == .exactly(1)) ||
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
        var symbols: [AnyExpression.Symbol: AnyExpression.SymbolEvaluator] = [
            .infix("+"): combine { $0.adding($1) },
            .infix("-"): combine { $0.adding($1.scaled(by: -1)) },
            .prefix("-"): { try polynomial($0[0]).scaled(by: -1) },
            .prefix("+"): { try polynomial($0[0]) },
            .infix("*"): combine { try $0.multiplied(by: $1) },
            .infix("/"): combine { lhs, rhs in
                guard rhs.a == 0, rhs.b == 0, rhs.c != 0 else { throw Unsupported.expression }
                return lhs.scaled(by: 1 / rhs.c)
            },
            .function("pow", arity: .exactly(2)): combine(power)
        ]
        for (name, evaluate) in PlotFunctions.unary {
            symbols[.function(name, arity: .exactly(1))] = constant(evaluate)
        }
        let expression = AnyExpression(input, options: .pureSymbols, constants: [variable: Self(b: 1)], symbols: symbols)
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
