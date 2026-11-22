import SwiftUI

enum PenWidth: CGFloat, CaseIterable {
    case fine = 1.3
    case medium = 2.5
    case broad = 5

    var label: String {
        switch self {
        case .fine: "Fine"
        case .medium: "Medium"
        case .broad: "Broad"
        }
    }

    func value(for tool: Tool) -> CGFloat {
        guard tool == .highlight else { return rawValue }
        switch self {
        case .fine: return 8
        case .medium: return 16
        case .broad: return 28
        }
    }

    static func range(for tool: Tool) -> ClosedRange<CGFloat> {
        tool == .highlight ? 6...36 : 1...10
    }
}

enum InkPenTip: String, CaseIterable {
    case pen, monoline, fountain

    var title: String {
        switch self {
        case .pen: "Pen"
        case .monoline: "Monoline"
        case .fountain: "Fountain"
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .monoline: "pencil.line"
        case .fountain: "pencil.tip.crop.circle"
        }
    }
}

struct InkPreferences: DynamicProperty {
    @AppStorage("folio.pen.color") private var penColor = Pigment.graphite
    @AppStorage("folio.pen.darkColor") private var darkPenColor = Pigment.cobalt
    @AppStorage("folio.marker.color") private var markerColor = Pigment.sunflower
    @AppStorage("folio.pen.width") private var penWidth = Double(PenWidth.medium.rawValue)
    @AppStorage("folio.marker.width") private var markerWidth = Double(PenWidth.medium.value(for: .highlight))
    @AppStorage("folio.pen.tip") private var tip = InkPenTip.monoline

    var penTip: Binding<InkPenTip> { $tip }

    func pigment(for tool: Tool, darkPaper: Bool = false) -> Binding<Pigment> {
        if tool == .highlight { return $markerColor }
        return darkPaper ? $darkPenColor : $penColor
    }

    func width(for tool: Tool) -> Binding<CGFloat> {
        let stored = tool == .highlight ? $markerWidth : $penWidth
        return Binding(get: { CGFloat(stored.wrappedValue) },
                       set: { stored.wrappedValue = Double($0) })
    }
}

extension Tool {
    func symbol(for penTip: InkPenTip) -> String {
        #if os(iOS)
        if self == .pen { return penTip.symbol }
        #endif
        return symbol
    }

    var isInkTool: Bool { self == .pen || self == .highlight }
    var brushName: String { self == .highlight ? "Highlighter" : "Pen" }

    var colors: [Pigment] {
        self == .highlight ? Pigment.markerColors : Pigment.penColors
    }

    var quickColors: [Pigment] {
        self == .highlight ? Pigment.markerColors : [.graphite, .snow, .cobalt, .scarlet, .rose]
    }
}
