import PencilKit
import Vision

struct MathInkRow: Sendable {
    let expression: [Mark]
    let rightSide: [Mark]
    let source: [Mark]
    let bounds: CGRect
    let hasEquals: Bool

    static func selection(_ marks: [Mark]) -> Self? {
        let selected = marks.filter { $0.generatedMath != true }
        guard !selected.isEmpty, selected.count <= 128,
              selected.allSatisfy({ !$0.highlighted && !$0.points.isEmpty }) else { return nil }
        let bounds = bounds(of: selected)
        guard !bounds.isNull, bounds.width <= 550, bounds.height <= 100 else { return nil }
        if let equation = recentEquation(selected), equation.source.count == selected.count { return equation }
        return Self(expression: selected, rightSide: [], source: selected, bounds: bounds, hasEquals: false)
    }

    static func recentEquation(_ marks: [Mark]) -> Self? {
        guard marks.count >= 3, let latest = marks.last, latest.generatedMath != true else { return nil }
        for index in (max(1, marks.count - 20)..<(marks.count - 1)).reversed() {
            guard let equals = equalsSign(marks[index], marks[index + 1]),
                  let equation = equation(in: marks, after: index, equals: equals),
                  equation.source.contains(where: { $0.id == latest.id }) else { continue }
            return equation
        }
        return nil
    }

    private static func equation(in marks: [Mark], after index: Int, equals: CGRect) -> Self? {
        let tolerance = max(12, min(36, equals.width))
        // Keep detached glyph parts such as the top of a handwritten seven.
        let lineTolerance = max(16, min(50, equals.width * 1.45))
        let candidates = marks.suffix(112).enumerated().compactMap { offset, mark -> (Mark, CGRect)? in
            let markIndex = marks.count - min(112, marks.count) + offset
            guard markIndex != index, markIndex != index + 1,
                  !mark.highlighted, mark.generatedMath != true else { return nil }
            let rect = bounds(of: mark)
            let distance = rect.midY - equals.midY
            // Superscripts sit above the line's normal glyph band.
            guard !rect.isNull, rect.height <= lineTolerance * 2,
                  distance <= lineTolerance, distance >= -1.75 * lineTolerance else { return nil }
            return (mark, rect)
        }
        let left = candidates.filter { $0.1.maxX <= equals.minX + 2 && $0.1.midX < equals.minX }
            .sorted { $0.1.maxX > $1.1.maxX }
        let right = candidates.filter { $0.1.minX >= equals.maxX - 2 && $0.1.midX > equals.maxX }
            .sorted { $0.1.minX < $1.1.minX }
        var cursor = equals.minX
        var leftIDs = Set<UUID>()
        for (mark, rect) in left {
            guard cursor - rect.maxX <= tolerance * 1.5, equals.minX - rect.minX <= 465 else { break }
            cursor = min(cursor, rect.minX)
            leftIDs.insert(mark.id)
        }
        guard !leftIDs.isEmpty else { return nil }
        cursor = equals.maxX
        var rightIDs = Set<UUID>()
        for (mark, rect) in right {
            guard rect.minX - cursor <= tolerance * 1.5, rect.maxX - equals.maxX <= 465 else { break }
            cursor = max(cursor, rect.maxX)
            rightIDs.insert(mark.id)
        }
        func strokes(onSide ids: Set<UUID>) -> [Mark] {
            let selected = marks.filter { ids.contains($0.id) }
            let baseline = selected.filter { Self.bounds(of: $0).midY >= equals.midY - lineTolerance }
            guard baseline.count != selected.count else { return selected }
            let baselineIDs = Set(baseline.map(\.id))
            if let raised = MathHandwriting.raisedExponent(in: selected),
               raised.base.allSatisfy({ baselineIDs.contains($0.id) }) {
                return selected
            }
            return baseline
        }
        let leftStrokes = strokes(onSide: leftIDs)
        let rightStrokes = strokes(onSide: rightIDs)
        guard !leftStrokes.isEmpty else { return nil }
        let source = leftStrokes + Array(marks[index...index + 1]) + rightStrokes
        let bounds = bounds(of: source)
        guard bounds.width <= 550 else { return nil }
        return Self(expression: leftStrokes, rightSide: rightStrokes, source: source, bounds: bounds, hasEquals: true)
    }

    func isPresent(in marks: [Mark]) -> Bool {
        let indexed = Dictionary(grouping: marks, by: \.id)
        return source.allSatisfy { previous in
            indexed[previous.id]?.contains { $0.points == previous.points } == true
        }
    }

    static func bounds(of marks: [Mark]) -> CGRect {
        marks.reduce(.null) { $0.union(bounds(of: $1)) }
    }

    private static func bounds(of mark: Mark) -> CGRect {
        mark.points.reduce(.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    private static func equalsSign(_ first: Mark, _ second: Mark) -> CGRect? {
        guard !first.highlighted, !second.highlighted, first.generatedMath != true, second.generatedMath != true else { return nil }
        let a = bounds(of: first), b = bounds(of: second)
        let width = max(a.width, b.width)
        guard width >= 5, width <= 65, min(a.width, b.width) >= width * 0.62,
              max(a.height, b.height) <= max(2, width * 0.20),
              abs(a.midX - b.midX) <= width * 0.28 else { return nil }
        let separation = abs(a.midY - b.midY)
        guard separation >= 2, separation <= min(25, width * 0.9) else { return nil }
        return a.union(b)
    }
}

struct MathReading {
    let input: String
    let needsReview: Bool

    let alternatives: [String]

    init(native: String?, optical: String?, alternatives: [String] = []) {
        let firstPass = [optical, native].compactMap { $0 }
        var seen: Set<String> = []
        let valid = (firstPass + alternatives).filter {
            let key = MathCalculation.normalized($0.lowercased()).filter { !$0.isWhitespace }
            return seen.insert(key).inserted && PageMath($0) != nil
        }
        input = valid.first ?? firstPass.first ?? ""
        self.alternatives = Array(valid.dropFirst().prefix(4))
        if let native, let optical, let a = PageMath(native), let b = PageMath(optical) {
            needsReview = a.isEquation || b.isEquation ?
                MathCalculation.normalized(native.lowercased()).filter { !$0.isWhitespace } !=
                MathCalculation.normalized(optical.lowercased()).filter { !$0.isWhitespace } : a.answer != b.answer
        } else {
            needsReview = valid.first.map { !firstPass.contains($0) } ?? true
        }
    }

}

enum MathHandwriting {
    @concurrent static func read(_ row: MathInkRow) async -> MathReading {
        let left = await candidates(row.expression)
        guard !row.rightSide.isEmpty, !Task.isCancelled else {
            return MathReading(native: left.native, optical: left.optical.first, alternatives: left.optical)
        }
        let right = await candidates(row.rightSide)
        func join(_ lhs: String?, _ rhs: String?) -> String? {
            guard let lhs, let rhs else { return nil }
            return lhs + " = " + rhs
        }
        let lhs = left.optical + [left.native, variableGlyph(row.expression)].compactMap { $0 }
        let rhs = right.optical + [right.native, variableGlyph(row.rightSide)].compactMap { $0 }
        let alternatives = lhs.flatMap { a in rhs.map { a + " = " + $0 } }
        let native = join(left.native, right.native)
        let optical = join(left.optical.first, right.optical.first)
        let split = MathReading(native: native, optical: optical, alternatives: alternatives)
        if PageMath(split.input) != nil && !split.needsReview { return split }
        // A loosely written letter often reads better in the context of the full equation.
        let whole = await candidates(row.source)
        // Restore a missing isolated letter from the whole line while keeping the
        // separately recognized power. A flat OCR reading can lose that power.
        let leftPower = lhs.first { $0.contains("^") }
        let rightPower = rhs.first { $0.contains("^") }
        if leftPower != nil || rightPower != nil {
            let readings = whole.optical + [whole.native].compactMap { $0 }
            let completed = readings.compactMap { reading -> String? in
                let sides = reading.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) }
                guard sides.count == 2 else { return nil }
                return join(leftPower ?? lhs.first ?? sides[0], rightPower ?? rhs.first ?? sides[1])
            }
            if let power = completed.first(where: { PageMath($0)?.graph != nil }) {
                return MathReading(native: power, optical: nil, alternatives: completed + alternatives)
            }
        }
        let context = MathReading(native: whole.native, optical: whole.optical.first,
                                  alternatives: whole.optical + alternatives)
        if PageMath(context.input)?.isEquation == true && !context.needsReview { return context }
        return MathReading(native: native ?? whole.native, optical: optical ?? whole.optical.first,
                           alternatives: [context.input] + whole.optical + alternatives)
    }

    private static func variableGlyph(_ marks: [Mark]) -> String? {
        guard marks.count == 2, let first = Diagonal(marks[0]), let second = Diagonal(marks[1]),
              first.slope * second.slope < 0 else { return nil }
        let positive = first.slope > 0 ? first : second
        let negative = first.slope < 0 ? first : second
        let y = (negative.intercept - positive.intercept) / (positive.slope - negative.slope)
        let forward = (y - positive.top.y) / positive.height
        let back = (y - negative.top.y) / negative.height
        if (0.24...0.76).contains(forward), (0.24...0.76).contains(back) { return "x" }
        if (0.78...1.17).contains(forward), (0.28...0.78).contains(back),
           negative.height >= positive.height * 1.25 { return "y" }
        return nil
    }

    private struct Diagonal {
        let top: CGPoint
        let height: CGFloat
        let slope: CGFloat
        var intercept: CGFloat { top.x - slope * top.y }

        init?(_ mark: Mark) {
            guard let first = mark.points.first, let last = mark.points.last else { return nil }
            let (top, bottom) = first.y < last.y ? (first, last) : (last, first)
            let height = bottom.y - top.y
            guard height >= 9 else { return nil }
            let slope = (bottom.x - top.x) / height
            guard (0.2...2.4).contains(abs(slope)),
                  mark.points.allSatisfy({ abs($0.x - top.x - ($0.y - top.y) * slope) <= max(2, height * 0.11) })
            else { return nil }
            self.top = top
            self.height = height
            self.slope = slope
        }
    }

    private static func bounds(_ mark: Mark) -> CGRect { MathInkRow.bounds(of: [mark]) }

    // Raised digits at the end of either side can be flattened into letters by OCR.
    static func raisedExponent(in marks: [Mark]) -> (base: [Mark], exponent: [Mark])? {
        guard marks.count > 1 else { return nil }
        let byPosition = marks.sorted { bounds($0).midX < bounds($1).midX }
        for count in 1...min(4, marks.count - 1) {
            let base = Array(byPosition.dropLast(count))
            let exponent = Array(byPosition.suffix(count))
            let a = MathInkRow.bounds(of: base), b = MathInkRow.bounds(of: exponent)
            guard a.height >= 12, b.height >= 4, b.height <= a.height * 0.76,
                  b.maxY <= a.midY, b.midY < a.midY - a.height * 0.35,
                  b.minX >= a.maxX - 2, b.minX - a.maxX <= a.height * 0.55 else { continue }
            let exponentIDs = Set(exponent.map(\.id))
            return (marks.filter { !exponentIDs.contains($0.id) }, marks.filter { exponentIDs.contains($0.id) })
        }
        return nil
    }

    private static func candidates(_ marks: [Mark]) async -> (native: String?, optical: [String]) {
        guard !Task.isCancelled else { return (nil, []) }
        if let (base, exponent) = raisedExponent(in: marks) {
            let digits = await recognize(exponent, tightCrop: true)
            let power = (digits.optical + [digits.native].compactMap { $0 }).first {
                (1...2).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber }
            }
            if let power {
                let reading = await candidates(base)
                let fallback = variableGlyph(base)
                let native = (reading.native ?? fallback).map { $0 + "^" + power }
                let optical = (reading.optical + [fallback].compactMap { $0 }).map { $0 + "^" + power }
                if native != nil || !optical.isEmpty { return (native, optical) }
            }
        }
        // OCR can omit a minus added after the rest of an expression was written.
        // Read the magnitude separately when a distinct leading dash is centered beside it.
        if marks.count >= 2,
           let first = marks.min(by: { bounds($0).minX < bounds($1).minX }) {
            let dash = bounds(first)
            let magnitude = marks.filter { $0.id != first.id }
            let rest = MathInkRow.bounds(of: magnitude)
            if dash.width >= 4, dash.height <= max(1.5, dash.width * 0.17),
               rest.height >= 7, dash.width <= rest.height * 1.4,
               rest.minX > dash.maxX + 0.5, rest.minX - dash.maxX <= rest.height,
               abs(dash.midY - rest.midY) <= rest.height * 0.27 {
                let read = await candidates(magnitude)
                let variable = variableGlyph(magnitude)
                return ((variable ?? read.native).map { "-" + $0 }, (variable.map { [$0] } ?? read.optical).map { "-" + $0 })
            }
        }
        return await recognize(marks)
    }

    private static func recognize(_ marks: [Mark], tightCrop: Bool = false) async -> (native: String?, optical: [String]) {
        var native: String?
        if #available(iOS 27.0, macOS 27.0, *) {
            let glyphs = marks.flatMap { $0.pencilDrawing?.strokes ?? [] }
            if !glyphs.isEmpty, marks.allSatisfy({ $0.pencilDrawing != nil }) {
                let recognizer = PKStrokeRecognizer(preferredLanguages: [Locale.Language(identifier: "en")])
                await recognizer.updateDrawing(PKDrawing(strokes: glyphs))
                native = await recognizer.recognizedText()
            }
        }
        guard !Task.isCancelled else { return (native, []) }
        var optical = readWithVision(marks, padding: tightCrop ? 3 : 9)
        // Single glyphs can fall below Vision's text detection threshold in a padded image.
        if optical.isEmpty && marks.count <= 4 {
            optical = readWithVision(marks, padding: tightCrop ? 9 : 3)
        }
        return (native, optical)
    }

    private static func readWithVision(_ marks: [Mark], padding: CGFloat) -> [String] {
        guard let image = handwritingImage(marks, padding: padding) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch { return [] }
        let observations = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        guard let first = observations.first,
              observations.allSatisfy({ abs(first.boundingBox.midY - $0.boundingBox.midY) < 0.34 }) else { return [] }
        var readings: [(text: String, score: Float)] = [("", 0)]
        for observation in observations {
            let candidates = observation.topCandidates(3)
            let combinations = readings.flatMap { prefix in candidates.map { candidate in
                (text: prefix.text.isEmpty ? candidate.string : prefix.text + " " + candidate.string,
                 score: prefix.score + candidate.confidence)
            } }
            readings = Array(combinations.sorted { $0.score > $1.score }.prefix(4))
        }
        return readings.map(\.text)
    }

    private static func handwritingImage(_ marks: [Mark], padding: CGFloat) -> CGImage? {
        let bounds = MathInkRow.bounds(of: marks).insetBy(dx: -padding, dy: -padding).integral
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0,
              bounds.width <= 650, bounds.height <= 140 else { return nil }
        let scale = min(6, 1800 / bounds.width)
        guard let ctx = CGContext(data: nil, width: Int(ceil(bounds.width * scale)),
                                  height: Int(ceil(bounds.height * scale)), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.translateBy(x: 0, y: CGFloat(ctx.height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
        ctx.setStrokeColor(gray: 0, alpha: 1)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for mark in marks {
            guard let first = mark.points.first else { continue }
            let width = min(4, max(1.4, mark.width))
            if mark.points.count == 1 {
                ctx.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
            } else {
                ctx.setLineWidth(width)
                ctx.addLines(between: mark.points)
                ctx.strokePath()
            }
        }
        return ctx.makeImage()
    }
}
