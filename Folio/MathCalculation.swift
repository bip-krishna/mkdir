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

        expression = normalized(expression)
            .replacingOccurrences(of: #"(?<=[0-9)])\s*x\s*(?=[0-9(])"#, with: "*", options: .regularExpression)
        guard isAllowed(expression),
              expression.contains(where: { $0.isASCII && $0.isNumber }) || expression.contains("pi")
        else { return nil }

        let names = expression.split(whereSeparator: { !$0.isLetter })
        guard names.allSatisfy({ ["sqrt", "pow", "abs", "pi"].contains($0) }),
              expression.dropFirst().contains(where: { "+-*/^".contains($0) }) ||
                names.contains(where: { ["sqrt", "pow", "abs"].contains($0) })
        else { return nil }

        guard let conventional = expandingPowers(expression) else { return nil }
        let calculation = NumericExpression(NumericExpression.parse(conventional, usingCache: false))
        guard let number = try? calculation.evaluate(), number.isFinite else { return nil }
        return format(number)
    }

    static func format(_ number: Double) -> String {
        number == 0 ? "0" : String(format: "%.12g", locale: Locale(identifier: "en_US_POSIX"), number)
    }

    static func normalized(_ expression: String) -> String {
        expression
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "·", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "⁄", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "²", with: "^2")
            .replacingOccurrences(of: "³", with: "^3")
            .replacingOccurrences(of: "π", with: "pi")
    }

    static func isAllowed(_ expression: String) -> Bool {
        expression.range(of: #"^[0-9a-z.,+*/^() -]+\z"#, options: .regularExpression) != nil
    }

    // Expression follows Swift-style prefix precedence. Convert powers to the
    // library's function calls so math notation keeps its usual precedence.
    static func expandingPowers(_ expression: String) -> String? {
        var characters = Array(expression)
        while let power = characters.lastIndex(of: "^") {
            let before = skippingSpaces(in: characters, from: power - 1, step: -1)
            var after = skippingSpaces(in: characters, from: power + 1, step: 1)
            let start = after
            while characters.indices.contains(after), characters[after] == "-" || characters[after] == "+" {
                after = skippingSpaces(in: characters, from: after + 1, step: 1)
            }
            guard let base = operand(in: characters, starting: before, step: -1),
                  let exponent = operand(in: characters, starting: after, step: 1)
            else { return nil }
            let lhs = String(characters[base])
            let rhs = String(characters[start..<exponent.upperBound])
            characters.replaceSubrange(base.lowerBound..<exponent.upperBound, with: "pow(\(lhs),\(rhs))")
        }
        return String(characters)
    }

    private static func skippingSpaces(in characters: [Character], from start: Int, step: Int) -> Int {
        var cursor = start
        while characters.indices.contains(cursor), characters[cursor].isWhitespace { cursor += step }
        return cursor
    }

    private static func operand(in characters: [Character], starting at: Int, step: Int) -> Range<Int>? {
        let opening: Character = step == 1 ? "(" : ")"
        let closing: Character = step == 1 ? ")" : "("
        let index = characters.indices
        func bare(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "." }
        guard index.contains(at) else { return nil }
        var cursor = at
        if bare(characters[cursor]) {
            repeat { cursor += step } while index.contains(cursor) && bare(characters[cursor])
            let following = skippingSpaces(in: characters, from: cursor, step: step)
            if step == 1, characters[at].isLetter, index.contains(following), characters[following] == opening {
                guard let end = operand(in: characters, starting: following, step: step) else { return nil }
                return at..<end.upperBound
            }
            return step == 1 ? at..<cursor : (cursor + 1)..<(at + 1)
        }
        guard characters[cursor] == opening else { return nil }
        var depth = 1
        cursor += step
        while index.contains(cursor), depth > 0 {
            if characters[cursor] == opening { depth += 1 }
            if characters[cursor] == closing { depth -= 1 }
            cursor += step
        }
        guard depth == 0 else { return nil }
        if step == 1 { return at..<cursor }
        let nameEnd = skippingSpaces(in: characters, from: cursor, step: step)
        if index.contains(nameEnd), characters[nameEnd].isLetter,
           let name = operand(in: characters, starting: nameEnd, step: step) {
            cursor = name.lowerBound - 1
        }
        return (cursor + 1)..<(at + 1)
    }
}
