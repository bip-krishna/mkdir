import Foundation

/// The stroke layout preserves punctuation that a text recognizer can drop.
enum MathInkOperators {
    enum Part {
        case ink([Mark])
        case symbol(Character)
    }

    static func parts(in marks: [Mark]) -> [Part]? {
        guard marks.count >= 3 else { return nil }
        let strokes = marks.map { (mark: $0, box: MathInkRow.bounds(of: [$0])) }
        let span = MathInkRow.bounds(of: marks)
        guard span.height >= 8 else { return nil }
        let heights = strokes.map { $0.box.height }.filter { $0 >= max(4, span.height * 0.15) }.sorted()
        guard !heights.isEmpty else { return nil }
        // The full bounds can be much taller than the writing itself when a
        // power is raised. Size small operators against the typical glyph.
        let height = min(56, max(8, heights[heights.count / 2]))
        let flats = strokes.filter { _, box in
            box.width >= max(4, height * 0.23) && box.height <= max(1.6, box.width * 0.23)
        }
        let dots = strokes.filter { _, box in max(box.width, box.height) <= min(4, height * 0.16) }
        var separators: [(Character, CGRect, Set<UUID>)] = []
        for (mark, box) in flats {
            let vertical = strokes.first { _, stem in
                stem.height >= box.width * 0.59 && stem.height <= box.width * 1.7
                    && stem.width <= max(2, stem.height * 0.25)
                    && abs(stem.midX - box.midX) <= box.width * 0.25
                    && stem.minY < box.midY - 2 && stem.maxY > box.midY + 2
                    && abs(stem.midY - box.midY) <= stem.height * 0.26
            }
            if let (stem, rect) = vertical {
                separators.append(("+", box.union(rect), [mark.id, stem.id]))
                continue
            }
            let aligned = dots.filter { _, dot in
                abs(dot.midX - box.midX) <= box.width * 0.22
                    && (max(2, box.width * 0.18)...(box.width * 0.8)).contains(abs(dot.midY - box.midY))
            }
            if let upper = aligned.first(where: { $0.box.midY < box.midY }),
               let lower = aligned.first(where: { $0.box.midY > box.midY }) {
                separators.append(("/", box.union(upper.box).union(lower.box), [mark.id, upper.mark.id, lower.mark.id]))
            } else {
                separators.append(("-", box, [mark.id]))
            }
        }
        let used = separators.filter { $0.0 == "/" }.reduce(into: Set<UUID>()) { $0.formUnion($1.2) }
        for (mark, box) in dots where !used.contains(mark.id) {
            separators.append((".", box, [mark.id]))
        }

        let separated = separators.filter { symbol, box, ids in
            let others = strokes.filter { !ids.contains($0.mark.id) }
            let leeway = symbol == "." ? 0.5 : 1.6
            // Use the body of the adjacent glyph. A cap stroke or a raised
            // exponent can be closer to the operator than the base glyph.
            func isGlyph(_ ink: CGRect) -> Bool {
                ink.height >= max(4, height * 0.22)
                    && (symbol == "." || abs(ink.midY - box.midY) <= max(5, ink.height * 0.58))
            }
            let leftInk = others.filter { $0.box.maxX <= box.minX + leeway && $0.box.midX < box.midX }
            let rightInk = others.filter { $0.box.minX >= box.maxX - leeway && $0.box.midX > box.midX }
            let before = leftInk.filter { isGlyph($0.box) }.max { $0.box.maxX < $1.box.maxX }
            let after = rightInk.filter { isGlyph($0.box) }.min { $0.box.minX < $1.box.minX }
            guard let before, let after, !others.contains(where: { mark, ink in
                mark.id != before.mark.id && mark.id != after.mark.id
                    && ink.minX < box.maxX - leeway && ink.maxX > box.minX + leeway
            }) else { return false }
            let band = before.box.union(after.box)
            let reach = max(before.box.height, after.box.height, height)
            let gapBefore = box.minX - (leftInk.map(\.box.maxX).max() ?? before.box.maxX)
            let gapAfter = (rightInk.map(\.box.minX).min() ?? after.box.minX) - box.maxX
            guard min(before.box.height, after.box.height) >= max(4, reach * 0.33),
                  max(gapBefore, gapAfter) <= reach * 1.45 else { return false }
            if symbol == "." {
                return box.midY >= band.minY + band.height * 0.64 && box.midY <= band.maxY + reach * 0.18
            }
            return abs(box.midY - band.midY) <= reach * 0.35
        }.sorted { $0.1.midX < $1.1.midX }
        guard (1...6).contains(separated.count) else { return nil }
        let operatorIDs = separated.reduce(into: Set<UUID>()) { $0.formUnion($1.2) }
        var parts: [Part] = []
        var edge = -CGFloat.infinity
        for (symbol, box, _) in separated {
            let operands = strokes.filter { !operatorIDs.contains($0.mark.id) && $0.box.midX > edge && $0.box.midX < box.midX }
            guard !operands.isEmpty else { return nil }
            parts += [.ink(operands.map(\.mark)), .symbol(symbol)]
            edge = box.midX
        }
        let suffix = strokes.filter { !operatorIDs.contains($0.mark.id) && $0.box.midX > edge }.map(\.mark)
        guard !suffix.isEmpty else { return nil }
        parts.append(.ink(suffix))
        return parts
    }
}
