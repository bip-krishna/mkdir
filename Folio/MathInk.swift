import PencilKit
import Vision

struct MathInkRow: Sendable {
    let expression: [Mark]
    let source: [Mark]
    let bounds: CGRect
    let hasEquals: Bool

    static func selection(_ marks: [Mark]) -> Self? {
        guard !marks.isEmpty, marks.count <= 128,
              marks.allSatisfy({ !$0.highlighted && !$0.points.isEmpty }) else { return nil }
        let bounds = bounds(of: marks)
        guard !bounds.isNull, bounds.width <= 550, bounds.height <= 100 else { return nil }
        let equal = marks.count > 2 && equalsSign(marks[marks.count - 2], marks[marks.count - 1]) != nil
        return Self(expression: equal ? Array(marks.dropLast(2)) : marks, source: marks, bounds: bounds, hasEquals: equal)
    }

    static func endingInEquals(_ marks: [Mark]) -> Self? {
        guard marks.count > 2,
              let equals = equalsSign(marks[marks.count - 2], marks[marks.count - 1]) else { return nil }
        // Walk left from the equals sign. Nearby marks on other lines and
        // isolated marks farther left belong to different writing.
        let tolerance = max(12, min(36, equals.width))
        // The equals sign is shorter than many digits. Keep the top bar of a
        // 7 and other separated strokes above the equal sign's centerline.
        let lineTolerance = max(16, min(50, equals.width * 1.45))
        let candidates = marks.dropLast(2).suffix(96).compactMap { mark -> (Mark, CGRect)? in
            guard !mark.highlighted else { return nil }
            let rect = bounds(of: mark)
            guard !rect.isNull, rect.maxX <= equals.minX + 2,
                  equals.minX - rect.maxX <= 470, rect.height <= tolerance * 2,
                  abs(rect.midY - equals.midY) <= lineTolerance else { return nil }
            return (mark, rect)
        }.sorted { $0.1.maxX > $1.1.maxX }

        var cursor = equals.minX
        var ids = Set<UUID>()
        for (item, rect) in candidates {
            guard cursor - rect.maxX <= tolerance * 1.5 else { break }
            cursor = min(cursor, rect.minX)
            ids.insert(item.id)
        }
        let expression = marks.dropLast(2).filter { ids.contains($0.id) }
        guard expression.count >= 2 else { return nil }
        let source = expression + marks.suffix(2)
        return Self(expression: expression, source: source, bounds: bounds(of: source), hasEquals: true)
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
        guard !first.highlighted, !second.highlighted else { return nil }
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

    init(native: String?, optical: String?) {
        let nativeAnswer = native.flatMap(MathCalculation.result)
        let opticalAnswer = optical.flatMap(MathCalculation.result)
        if opticalAnswer != nil { input = optical ?? "" }
        else if nativeAnswer != nil { input = native ?? "" }
        else { input = optical ?? native ?? "" }
        needsReview = nativeAnswer != nil && opticalAnswer != nil && nativeAnswer != opticalAnswer
    }
}

enum MathHandwriting {
    @concurrent static func read(_ marks: [Mark]) async -> MathReading {
        var native: String?
        if #available(iOS 27.0, macOS 27.0, *) {
            let glyphs = marks.flatMap { $0.pencilDrawing?.strokes ?? [] }
            if !glyphs.isEmpty, marks.allSatisfy({ $0.pencilDrawing != nil }) {
                let recognizer = PKStrokeRecognizer(preferredLanguages: [Locale.Language(identifier: "en")])
                await recognizer.updateDrawing(PKDrawing(strokes: glyphs))
                native = await recognizer.recognizedText()
            }
        }
        let optical = Task.isCancelled ? nil : readWithVision(marks)
        return MathReading(native: native, optical: optical)
    }

    private static func readWithVision(_ marks: [Mark]) -> String? {
        guard let image = handwritingImage(marks) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
            let observations = request.results ?? []
            let sorted = observations.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            if let left = sorted.first,
               sorted.allSatisfy({ abs(left.boundingBox.midY - $0.boundingBox.midY) < 0.34 }) {
                let result = sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                if !result.isEmpty { return result }
            }
        } catch { return nil }
        return nil
    }

    private static func handwritingImage(_ marks: [Mark]) -> CGImage? {
        let bounds = MathInkRow.bounds(of: marks).insetBy(dx: -9, dy: -9).integral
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
