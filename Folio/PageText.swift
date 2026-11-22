import CoreText
import Foundation

struct PageText: Identifiable, Codable, Equatable {
    var id = UUID()
    var origin: CGPoint
    var text = ""
}

extension Leaf {
    var textInk: CGColor { stock == .midnight && pdfPage == nil ? CGColor(gray: 0.96, alpha: 1) : Pigment.graphite.color }

    var textMargin: CGFloat { min(40, min(size.width, size.height) * 0.08) }

    var allText: [PageText] {
        let legacy = PageText(id: id, origin: CGPoint(x: textMargin, y: textMargin), text: text)
        return (text.isEmpty ? [] : [legacy]) + (textBlocks ?? [])
    }

    mutating func setText(_ block: PageText) {
        if block.id == id { text = block.text; return }
        var blocks = textBlocks ?? []
        if let index = blocks.firstIndex(where: { $0.id == block.id }) {
            if block.text.isEmpty { blocks.remove(at: index) }
            else { blocks[index] = block }
        } else if !block.text.isEmpty { blocks.append(block) }
        textBlocks = blocks.isEmpty ? nil : blocks
    }

    func textArea(for block: PageText) -> CGRect {
        let inset = block.id == id ? textMargin : 4
        return CGRect(origin: block.origin, size: CGSize(
            width: max(1, size.width - block.origin.x - inset),
            height: max(1, size.height - block.origin.y - inset)))
    }

    func occupiedArea(for block: PageText) -> CGRect {
        let area = textArea(for: block)
        let measure = Paper.textSetter(block.text + "\u{200B}")
        let used = CTFramesetterSuggestFrameSizeWithConstraints(measure, CFRange(), nil,
            CGSize(width: area.width, height: .greatestFiniteMagnitude), nil)
        return CGRect(origin: area.origin, size: CGSize(
            width: min(area.width, max(24, ceil(used.width) + 3)),
            height: min(area.height, max(24, ceil(used.height) + 4))))
    }

    func textTarget(at point: CGPoint) -> PageText {
        if let hit = allText.reversed().first(where: { occupiedArea(for: $0).insetBy(dx: -4, dy: -3).contains(point) }) { return hit }
        return PageText(origin: CGPoint(x: max(0, min(point.x, size.width - 38)),
                                        y: max(0, min(point.y, size.height - 30))))
    }
}
