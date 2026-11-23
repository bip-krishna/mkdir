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
        guard marks.count >= 3, let latest = marks.last, latest.generatedMath != true,
              !latest.highlighted, !latest.points.isEmpty else { return nil }
        let nearby = marks.suffix(176).compactMap { mark -> (Mark, CGRect)? in
            guard !mark.highlighted, mark.generatedMath != true, !mark.points.isEmpty else { return nil }
            return (mark, bounds(of: mark))
        }
        let recent = bounds(of: latest)
        let bars = nearby.filter { _, rect in
            (4...65).contains(rect.width) && rect.height <= max(2, rect.width * 0.29)
                && abs(rect.midY - recent.midY) <= 85
                && abs(rect.midX - recent.midX) <= 550
        }
        var anchors: [(CGRect, Set<UUID>, CGFloat)] = []
        for i in bars.indices {
            let (first, a) = bars[i]
            for (second, b) in bars.dropFirst(i + 1) {
                guard let rank = equalsRank(a, b) else { continue }
                let box = a.union(b)
                let ids: Set<UUID> = [first.id, second.id]
                // A stem crossing both bars usually belongs to a letter or digit.
                if nearby.contains(where: { mark, rect in
                    !ids.contains(mark.id) && rect.height >= abs(a.midY - b.midY)
                        && rect.minY <= min(a.midY, b.midY) + 1 && rect.maxY >= max(a.midY, b.midY) - 1
                        && rect.minX <= box.maxX && rect.maxX >= box.minX
                }) { continue }
                let distance = abs(recent.midY - box.midY) + abs(recent.midX - box.midX) * 0.065
                anchors.append((box, ids, (ids.contains(latest.id) ? -100 : distance) + rank))
            }
        }
        for (box, ids, _) in anchors.sorted(by: { $0.2 < $1.2 }) {
            if let row = equation(in: nearby, equals: box, bars: ids),
               row.source.contains(where: { $0.id == latest.id }) { return row }
        }
        return nil
    }

    private static func equation(in nearby: [(Mark, CGRect)], equals: CGRect, bars: Set<UUID>) -> Self? {
        let tolerance = max(12, min(36, equals.width))
        let lineTolerance = max(16, min(50, equals.width * 1.45))
        let candidates = nearby.filter { mark, rect in
            let distance = rect.midY - equals.midY
            return !bars.contains(mark.id) && rect.height <= lineTolerance * 2
                && distance <= lineTolerance && distance >= -1.75 * lineTolerance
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
            let selected = candidates.filter { ids.contains($0.0.id) }
            let baseline = selected.filter { $0.1.midY >= equals.midY - lineTolerance }.map { $0.0 }
            let ordered = selected.map { $0.0 }
            guard baseline.count != ordered.count else { return ordered }
            let baselineIDs = Set(baseline.map(\.id))
            let parts = MathInkOperators.parts(in: ordered) ?? [.ink(ordered)]
            let exponentIDs: Set<UUID> = Set(parts.flatMap { part -> [UUID] in
                guard case .ink(let operand) = part,
                      let raised = MathHandwriting.raisedExponent(in: operand),
                      raised.base.allSatisfy({ baselineIDs.contains($0.id) }) else { return [] }
                return raised.exponent.map(\.id)
            })
            return ordered.filter { baselineIDs.contains($0.id) || exponentIDs.contains($0.id) }
        }
        let leftStrokes = strokes(onSide: leftIDs)
        let rightStrokes = strokes(onSide: rightIDs)
        guard !leftStrokes.isEmpty else { return nil }
        let source = leftStrokes + nearby.compactMap { bars.contains($0.0.id) ? $0.0 : nil } + rightStrokes
        let bounds = bounds(of: source)
        guard source.count <= 128, bounds.width <= 550 else { return nil }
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

    private static func equalsRank(_ a: CGRect, _ b: CGRect) -> CGFloat? {
        let width = max(a.width, b.width)
        let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let separation = abs(a.midY - b.midY)
        guard min(a.width, b.width) >= width * 0.57, overlap >= width * 0.56,
              separation >= 2, separation <= min(24, width * 0.72),
              abs(a.height - b.height) <= max(2.5, width * 0.18) else { return nil }
        return abs(a.midX - b.midX) + abs(a.width - b.width) * 0.2 + separation * 0.12
    }

}

struct MathReading {
    let input: String
    let needsReview: Bool

    let alternatives: [String]

    init(native: String?, optical: String?, alternatives: [String] = [], guided: [String] = []) {
        let firstPass = [optical, native].compactMap { $0 }
        let preferred = guided.first { PageMath($0) != nil }
        var seen: Set<String> = []
        let ranked = ([preferred].compactMap { $0 } + firstPass + guided + alternatives).filter {
            seen.insert(Self.key($0)).inserted && PageMath($0) != nil
        }
        input = ranked.first ?? firstPass.first ?? ""
        self.alternatives = Array(ranked.dropFirst().prefix(4))

        if let preferred, let math = PageMath(preferred) {
            let symbols = Self.symbols(in: preferred)
            let comparable = firstPass.filter { Self.symbols(in: $0) == symbols && PageMath($0) != nil }
            let matching = comparable.contains { !Self.differs($0, from: preferred, math: math) }
            let disagrees = comparable.contains { Self.differs($0, from: preferred, math: math) }
            let competing = guided.dropFirst().contains { Self.differs($0, from: preferred, math: math) }
            needsReview = disagrees || (!matching && competing)
        } else if let native, let optical, let math = PageMath(optical), PageMath(native) != nil {
            needsReview = Self.differs(native, from: optical, math: math)
        } else {
            needsReview = ranked.first.map { !firstPass.contains($0) } ?? true
        }
    }

    private static func key(_ input: String) -> String {
        MathCalculation.normalized(input.lowercased()).filter { !$0.isWhitespace }
    }

    private static func symbols(in input: String) -> String {
        key(input).filter { "+-*/^.=".contains($0) }
    }

    private static func differs(_ candidate: String, from expected: String, math: PageMath) -> Bool {
        guard let alternative = PageMath(candidate) else { return false }
        if math.isEquation || alternative.isEquation { return key(candidate) != key(expected) }
        return math.answer != alternative.answer
    }

}

enum MathHandwriting {
    @concurrent static func read(_ row: MathInkRow) async -> MathReading {
        let left = await candidates(row.expression)
        let leftLayout = await laidOut(row.expression)
        guard !row.rightSide.isEmpty, !Task.isCancelled else {
            return MathReading(native: left.native, optical: left.optical.first, alternatives: left.optical, guided: leftLayout)
        }
        let right = await candidates(row.rightSide)
        let rightLayout = await laidOut(row.rightSide)
        func join(_ lhs: String?, _ rhs: String?) -> String? {
            guard let lhs, let rhs else { return nil }
            return lhs + " = " + rhs
        }
        let lhs = left.optical + [left.native, variableGlyph(row.expression)].compactMap { $0 }
        let rhs = right.optical + [right.native, variableGlyph(row.rightSide)].compactMap { $0 }
        let alternatives = lhs.flatMap { a in rhs.map { a + " = " + $0 } }
        let native = join(left.native, right.native)
        let optical = join(left.optical.first, right.optical.first)
        let hasLayout = !leftLayout.isEmpty || !rightLayout.isEmpty
        let guided = hasLayout ? combine(leftLayout.isEmpty ? lhs : leftLayout, rightLayout.isEmpty ? rhs : rightLayout) : []
        let split = MathReading(native: native, optical: optical, alternatives: alternatives, guided: guided)
        if PageMath(split.input) != nil && !split.needsReview { return split }
        // A loosely written letter often reads better in the context of the full equation.
        let whole = await candidates(row.source)
        if hasLayout {
            let readings = whole.optical + [whole.native].compactMap { $0 }
            let completed = readings.flatMap { reading -> [String] in
                let sides = reading.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespaces) }
                guard sides.count == 2 else { return [] }
                return combine(leftLayout.isEmpty ? [sides[0]] : leftLayout, rightLayout.isEmpty ? [sides[1]] : rightLayout)
            }
            if (guided + completed).contains(where: { PageMath($0) != nil }) {
                return MathReading(native: native ?? whole.native, optical: optical ?? whole.optical.first,
                                   alternatives: alternatives + readings, guided: guided + completed)
            }
        }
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

    private static func combine(_ left: [String], _ right: [String], separator: String = " = ") -> [String] {
        var seen: Set<String> = []
        // A one-step change on either side ranks ahead of two simultaneous guesses.
        return (0..<(left.count + right.count)).flatMap { rank in
            left.indices.compactMap { i -> String? in
                let j = rank - i
                guard right.indices.contains(j) else { return nil }
                return left[i] + separator + right[j]
            }
        }.filter { seen.insert($0.lowercased().filter { !$0.isWhitespace }).inserted }
    }

    private static func laidOut(_ marks: [Mark]) async -> [String] {
        guard !Task.isCancelled, let parts = MathInkOperators.parts(in: marks) else { return [] }
        var output = [""]
        for part in parts {
            switch part {
            case .symbol(let symbol):
                output = output.map { $0 + String(symbol) }
            case .ink(let operand):
                let read = await candidates(operand)
                let options = [read.optical.first, read.native, variableGlyph(operand)].compactMap { $0 }
                    + Array(read.optical.dropFirst().prefix(1))
                let cleaned = options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard !cleaned.isEmpty, !Task.isCancelled else { return [] }
                output = Array(combine(output, cleaned, separator: "").prefix(4))
            }
        }
        return output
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
