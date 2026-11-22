import Expression
import Foundation

enum MathCalculation {
    static func result(for input: String) -> String? {
        guard input.count <= 120 else { return nil }
        var expression = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if expression.last == "=" {
            expression.removeLast()
            expression = expression.trimmingCharacters(in: .whitespaces)
        }

        expression = expression
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "·", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "⁄", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "π", with: "pi")
            .replacingOccurrences(of: "²", with: "^2")
            .replacingOccurrences(of: "³", with: "^3")
            .replacingOccurrences(of: #"(?<=[0-9)])\s*x\s*(?=[0-9(])"#, with: "*", options: .regularExpression)
        guard expression.range(of: #"^[0-9a-z.,+*/^() -]+$"#, options: .regularExpression) != nil,
              expression.contains(where: { $0.isASCII && $0.isNumber }) || expression.contains("pi")
        else { return nil }

        let names = expression.split(whereSeparator: { !$0.isLetter })
        guard names.allSatisfy({ ["sqrt", "pow", "abs", "pi"].contains($0) }),
              expression.dropFirst().contains(where: { "+-*/^".contains($0) }) ||
                names.contains(where: { ["sqrt", "pow", "abs"].contains($0) })
        else { return nil }

        let calculation = NumericExpression(expression, symbols: [
            .infix("^"): { pow($0[0], $0[1]) }
        ])
        guard let number = try? calculation.evaluate(), number.isFinite else { return nil }
        if number == 0 { return "0" }
        return String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), number)
    }
}
