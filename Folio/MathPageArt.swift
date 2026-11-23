import CoreGraphics
import CoreText
import Foundation

struct MathPlot {
    static let paperInset: CGFloat = 26
    let function: MathFunction
    let limit: Double
    let center: CGPoint
    let segments: [[CGPoint]]

    init(function: MathFunction, limit: Double = 10, center: CGPoint = .zero, legacy: Bool = false) {
        self.function = function
        self.limit = limit
        self.center = center
        segments = function.samples(in: (center.x - limit)...(center.x + limit),
                                    output: (center.y - limit)...(center.y + limit), legacy: legacy)
    }

    static func fitting(_ function: MathFunction, preferred: Double) -> Self {
        let plot = Self(function: function, limit: preferred)
        if !plot.segments.isEmpty { return plot }
        for limit in PlotScale.levels where limit > preferred {
            let candidate = Self(function: function, limit: limit)
            if !candidate.segments.isEmpty { return candidate }
        }
        return plot
    }

}

extension Leaf {
    func mathAnswer(_ text: String, for row: MathInkRow, beside: Bool, previousBounds: CGRect? = nil) -> [Mark]? {
        let height = max(12, min(33, row.bounds.height * 0.76))
        let width = max(1.3, min(3.6, row.source.first?.width ?? 2.5))
        let pigment = row.source.first?.pigment ?? .graphite
        let strokes = MathLettering.strokes(text, height: height, width: width, pigment: pigment)
        guard !strokes.isEmpty else { return nil }
        let right = CGPoint(x: row.bounds.maxX + 8, y: row.bounds.midY - height / 2)
        let below = CGPoint(x: row.bounds.minX, y: row.bounds.maxY + 8)
        return placeMath(strokes, origins: beside ? [right, below] : [below], obstacles: mathObstacles, previousBounds: previousBounds)
    }

    static func plotSide(on size: CGSize) -> CGFloat { min(204, min(size.width, size.height) - 36) }

    func mathGraph(_ plot: MathPlot, for row: MathInkRow, previousBounds: CGRect? = nil, legacyStyle: Bool = false) -> [Mark]? {
        guard previousBounds != nil || !plot.segments.isEmpty else { return nil }
        let side = Self.plotSide(on: size)
        guard side >= 80 else { return nil }
        let marks = plot.strokes(side: side, dark: stock == .midnight && pdfPage == nil, legacyStyle: legacyStyle)
        if let previousBounds {
            return NotebookPlot.place(marks, at: previousBounds.origin, on: size)
        }
        let obstacles = mathObstacles
        let preferred = CGPoint(x: max(15, min(row.bounds.minX + 10, size.width - side - 18)),
                                y: row.bounds.maxY + 20)
        let right = CGPoint(x: row.bounds.maxX + 18, y: max(18, row.bounds.midY - side / 2))
        let left = CGPoint(x: row.bounds.minX - side - 24, y: right.y)
        let above = CGPoint(x: preferred.x, y: row.bounds.minY - side - 20)
        let rows = stride(from: CGFloat(18), to: size.height - side, by: 28)
            .sorted { abs($0 - preferred.y) < abs($1 - preferred.y) }
        let offsets = [preferred, right, left, above] + rows.flatMap { top in
            stride(from: CGFloat(20), to: size.width - side, by: 28).map { CGPoint(x: $0, y: top) }
        }
        return placeMath(marks, origins: offsets, obstacles: obstacles, previousBounds: previousBounds)
    }

    private var mathObstacles: [CGRect] {
        (ink ?? []).compactMap { mark in
            let bounds = MathInkRow.bounds(of: [mark])
            return bounds.isNull ? nil : bounds.insetBy(dx: -mark.width / 2, dy: -mark.width / 2)
        } + allText.map { occupiedArea(for: $0) }
    }

    private func placeMath(_ strokes: [Mark], origins: [CGPoint], obstacles: [CGRect], previousBounds: CGRect?) -> [Mark]? {
        let bounds = MathInkRow.bounds(of: strokes).insetBy(dx: -3, dy: -3)
        let page = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
        let previous = previousBounds.map { CGPoint(x: $0.minX - bounds.minX - 3, y: $0.minY - bounds.minY - 3) }
        for origin in previous.map({ [$0] + origins }) ?? origins {
            let adjusted = CGPoint(x: max(5 - bounds.minX, min(origin.x, page.maxX - bounds.maxX)),
                                   y: max(5 - bounds.minY, origin.y))
            let block = bounds.offsetBy(dx: adjusted.x, dy: adjusted.y)
            if page.contains(block), !obstacles.contains(where: { $0.intersects(block) }) {
                let offset = CGSize(width: adjusted.x, height: adjusted.y)
                return strokes.map { $0.translated(by: offset) }
            }
        }
        return nil
    }
}

extension MathPlot {
    func strokes(side: CGFloat, dark: Bool, legacyStyle: Bool = false, includeCurve: Bool = true) -> [Mark] {
        if !legacyStyle { return sketchStrokes(side: side, dark: dark, includeCurve: includeCurve) }
        let axis: Pigment = dark ? .snow : .graphite
        let curve: Pigment = dark ? .sky : .ocean
        let middle = side / 2
        let captionSize: CGFloat = 8
        func line(_ points: [CGPoint], color: Pigment, width: CGFloat) -> Mark {
            Mark(points: points, pigment: color, width: width, highlighted: false, generatedMath: true)
        }
        func caption(_ text: String, x: CGFloat, y: CGFloat) -> [Mark] {
            MathLettering.strokes(text, height: captionSize, width: 1.05, pigment: axis)
                .map { $0.translated(by: CGSize(width: x, height: y)) }
        }
        var marks = [
            line([CGPoint(x: 0, y: middle), CGPoint(x: side, y: middle)], color: axis, width: 1.25),
            line([CGPoint(x: middle, y: 0), CGPoint(x: middle, y: side)], color: axis, width: 1.25)
        ]
        for position in [CGFloat(0), side / 4, side * 3 / 4, side] {
            marks.append(line([CGPoint(x: position, y: middle - 3), CGPoint(x: position, y: middle + 3)], color: axis, width: 1.25))
            marks.append(line([CGPoint(x: middle - 3, y: position), CGPoint(x: middle + 3, y: position)], color: axis, width: 1.25))
        }
        let number = limit.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.significantDigits(1...3)))
        marks += caption("-" + number, x: 0, y: middle + 7)
        marks += caption(number, x: side - 14, y: middle + 7)
        marks += caption(number, x: middle - 16, y: 0)
        marks += caption("-" + number, x: middle - 19, y: side - 7)
        marks += caption(function.argument, x: side + 5, y: middle - 4)
        marks += caption(function.output, x: middle + 6, y: -5)
        marks += caption("0", x: middle + 5, y: middle + 7)
        for segment in segments {
            let points = segment.map { CGPoint(x: middle * (1 + $0.x / limit),
                                               y: middle * (1 - $0.y / limit)) }
            marks.append(line(points, color: curve, width: 2.4))
        }
        return marks
    }
    static func curvePigments(dark: Bool) -> (ink: Pigment, wash: Pigment) {
        (Pigment(rawValue: dark ? "#FFC4DD" : "#895081") ?? .rose,
         Pigment(rawValue: dark ? "#594967" : "#E9D4EF") ?? .rose)
    }

    private func sketchStrokes(side: CGFloat, dark: Bool, includeCurve: Bool) -> [Mark] {
        let axis = Pigment(rawValue: dark ? "#EADDF4" : "#514461") ?? .graphite
        let grid = Pigment(rawValue: dark ? "#464057" : "#E8DCEB") ?? .graphite
        let (curve, wash) = Self.curvePigments(dark: dark)
        let inset = Self.paperInset
        let width = side - 2 * inset
        let edge = side - inset
        func path(_ points: [CGPoint], _ color: Pigment, width: CGFloat) -> Mark {
            Mark(points: points, pigment: color, width: width, highlighted: false, generatedMath: true)
        }
        func note(_ text: String, x: CGFloat, y: CGFloat, centered: Bool = false) -> [Mark] {
            let marks = MathLettering.strokes(text, height: 8, width: 1.05, pigment: axis)
            let bounds = MathInkRow.bounds(of: marks)
            let left = max(1, min(x - (centered ? bounds.midX : 0), side - bounds.maxX))
            return marks.map { $0.translated(by: CGSize(width: left, height: y)) }
        }
        func number(_ value: Double) -> String {
            value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.significantDigits(1...3)))
        }
        var marks: [Mark] = []
        // End marks keep the little paper square's placement stable while panning.
        for step in 0...8 {
            let p = inset + width * CGFloat(step) / 8
            marks.append(path([CGPoint(x: inset, y: p), CGPoint(x: edge, y: p)], grid, width: 0.65))
            marks.append(path([CGPoint(x: p, y: inset), CGPoint(x: p, y: edge)], grid, width: 0.65))
        }
        let zeroX = inset + width * (1 - center.x / limit) / 2
        let zeroY = inset + width * (1 + center.y / limit) / 2
        if (inset...edge).contains(zeroX) {
            marks.append(path([CGPoint(x: zeroX - 0.25, y: inset), CGPoint(x: zeroX + 0.25, y: edge)], axis, width: 1.25))
        }
        if (inset...edge).contains(zeroY) {
            marks.append(path([CGPoint(x: inset, y: zeroY + 0.25), CGPoint(x: edge, y: zeroY - 0.25)], axis, width: 1.25))
        }
        for segment in segments where includeCurve {
            let points = segment.map { CGPoint(x: inset + width * (1 + ($0.x - center.x) / limit) / 2,
                                                y: inset + width * (1 - ($0.y - center.y) / limit) / 2) }
            marks.append(path(points, wash, width: 5.2))
            var stroke = path(points, curve, width: 2.6)
            stroke.pressures = points.indices.map { 1 + 0.16 * sin(Double($0) / 5) }
            marks.append(stroke)
        }
        marks += note(number(center.x - limit), x: inset, y: edge + 4, centered: true)
        marks += note(number(center.x + limit), x: edge, y: edge + 4, centered: true)
        marks += note(number(center.y + limit), x: inset / 2, y: inset - 4, centered: true)
        marks += note(number(center.y - limit), x: inset / 2, y: edge - 7, centered: true)
        marks += note(function.verticalLabel, x: side / 2, y: 5, centered: true)
        marks += note(function.horizontalLabel, x: side / 2, y: edge + 4, centered: true)
        marks.append(path([.zero, CGPoint(x: side, y: 0), CGPoint(x: side, y: side),
                           CGPoint(x: 0, y: side), .zero], grid, width: 0.65))
        return marks
    }

}

private enum MathLettering {
    // Centerlines at a 10-unit cap height keep numbers and symbols editable as ink.
    // Round stroke ends and open shapes use the same renderer as Folio's pen.
    private static let glyphs: [Character: [[(CGFloat, CGFloat)]]] = [
        "0": [[(5,0),(2.1,0.7),(0.8,3.1),(0.8,7.6),(2.8,9.8),(5.8,9.4),(7,6.9),(7.2,3),(6.4,1),(5,0)]],
        "1": [[(1.6,3.1),(3.2,2.1),(4.8,0.2),(4.6,9.9)]],
        "2": [[(1.1,2.4),(2,0.8),(4.4,0.3),(6.2,1.3),(6.4,3.2),(4.7,5.4),(1.1,9.5),(6.8,9.7)]],
        "3": [[(1.1,1.2),(3.7,0.3),(5.8,0.9),(6.4,2.5),(5.2,4),(3.6,4.5),(5.5,4.8),(6.6,6.4),(6,8.5),(4.2,9.7),(1.4,9.2)]],
        "4": [[(5.7,0.6),(0.7,6.3),(7.2,6.5)],[(5.7,0.6),(5.5,9.9)]],
        "5": [[(6.8,0.3),(1.7,0.6),(1.2,4.5),(3.8,4.1),(6.2,5.3),(6.6,7.2),(5.4,9.2),(3,9.8),(1.1,9)]],
        "6": [[(6.5,0.9),(4.8,0.4),(2.8,1.5),(1.3,4.5),(1.3,7.8),(2.6,9.6),(5.1,9.7),(6.7,8.2),(6.6,5.9),(4.8,4.6),(1.6,5)]],
        "7": [[(0.9,0.8),(6.9,0.5),(4.6,4.3),(2.8,9.8)]],
        "8": [[(4.2,4.7),(1.9,3.3),(1.4,1.7),(2.9,0.4),(5.2,0.3),(6.5,1.4),(6.3,3.1),(4.2,4.7),(1.6,6.2),(1,7.8),(2.3,9.4),(5,9.8),(6.9,8.4),(6.7,6.5),(4.2,4.7)]],
        "9": [[(6.4,5.4),(4.4,5.8),(2,5.2),(1.2,3.7),(1.4,1.8),(3.1,0.5),(5.3,0.7),(6.6,2.2),(6.6,5.5),(5.1,8.8),(3.2,9.8)]],
        "x": [[(1.2,4),(6.5,9.7)],[(6.6,3.8),(1,9.4)]],
        "y": [[(1,4),(2.5,7.3),(4.7,8),(6.4,4)],[(6.4,4),(4.5,9.8),(2.7,12)]],
        "e": [[(1.2,6.7),(6.6,6.4),(6,4.8),(4.5,4),(2.5,4.4),(1.1,6.2),(1.7,8.7),(4,9.5),(6.5,8.7)]],
        ".": [[(2.1,9.4),(2.45,9.45)]],
        ",": [[(3,9.1),(2,11.2)]],
        "-": [[(1,5.5),(6.5,5.2)]],
        "+": [[(1,5.3),(7,5.2)],[(4,2.1),(3.9,8.2)]],
        "=": [[(1,3.9),(7,3.7)],[(1.1,6.8),(7,6.6)]]
    ]

    static func strokes(_ text: String, height: CGFloat, width: CGFloat, pigment: Pigment) -> [Mark] {
        let scale = height / 10
        var cursor: CGFloat = 0
        var result: [Mark] = []
        for character in text {
            if character == " " { cursor += 4 * scale; continue }
            guard let paths = glyphs[character] else {
                guard character.isLetter, let outline = letter(character, height: height) else { return [] }
                for path in outline.paths {
                    result.append(Mark(points: path.map { CGPoint(x: cursor + $0.x, y: $0.y) },
                                       pigment: pigment, width: min(width, height * 0.065),
                                       highlighted: false, generatedMath: true))
                }
                cursor += outline.advance
                continue
            }
            result += paths.map { path in
                let points = path.map { CGPoint(x: cursor + $0.0 * scale, y: $0.1 * scale) }
                return Mark(points: points, pigment: pigment, width: width, highlighted: false, generatedMath: true)
            }
            cursor += (character == "." || character == "," ? 4.5 : 9) * scale
        }
        return result
    }

    // Convert Folio's handwriting face into ordinary on-page ink, including fallback fonts
    // selected by Core Text for scripts outside that face.
    private static func letter(_ character: Character, height: CGFloat) -> (paths: [[CGPoint]], advance: CGFloat)? {
        let string = String(character) as CFString
        let face = CTFontCreateWithName("BradleyHandITCTT-Bold" as CFString, height * 1.4, nil)
        let font = CTFontCreateForString(face, string, CFRange(location: 0, length: CFStringGetLength(string)))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(character), attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]))
        var paths: [[CGPoint]] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            for i in 0..<CTRunGetGlyphCount(run) {
                var glyph: CGGlyph = 0
                var position = CGPoint.zero
                let range = CFRange(location: i, length: 1)
                CTRunGetGlyphs(run, range, &glyph)
                CTRunGetPositions(run, range, &position)
                guard let shape = CTFontCreatePathForGlyph(font, glyph, nil) else { return nil }
                var points: [CGPoint] = []
                shape.applyWithBlock { element in
                    let curve = element.pointee
                    func point(_ i: Int) -> CGPoint {
                        CGPoint(x: curve.points[i].x + position.x, y: height - curve.points[i].y - position.y)
                    }
                    switch curve.type {
                    case .moveToPoint:
                        if !points.isEmpty { paths.append(points) }
                        points = [point(0)]
                    case .addLineToPoint: points.append(point(0))
                    case .addQuadCurveToPoint, .addCurveToPoint:
                        guard let start = points.last else { return }
                        let controls = [start] + (curve.type == .addCurveToPoint ? [point(0), point(1), point(2)] : [point(0), point(1)])
                        for step in 1...6 {
                            let t = CGFloat(step) / 6
                            var polygon = controls
                            while polygon.count > 1 {
                                polygon = zip(polygon, polygon.dropFirst()).map { a, b in
                                    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                                }
                            }
                            points.append(polygon[0])
                        }
                    case .closeSubpath:
                        if let start = points.first { points.append(start); paths.append(points); points = [] }
                    @unknown default: break
                    }
                }
                if !points.isEmpty { paths.append(points) }
            }
        }
        return paths.isEmpty ? nil : (paths, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + height * 0.08)
    }
}
