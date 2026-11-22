#if os(iOS)
import SwiftUI

struct PencilToolWheel: View {
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    let penTip: InkPenTip
    let anchor: UnitPoint
    let inspect: (PencilPalette) -> Void
    let close: () -> Void

    @State private var ring = Ring.tools
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private enum Ring { case tools, colors, widths }
    private let tools: [Tool] = [.pen, .highlight, .erase, .lasso, .text, .hand]
    private var brush: Tool { tool.isInkTool ? tool : .pen }

    var body: some View {
        GeometryReader { area in
            let diameter = min(210, min(area.size.width, area.size.height) - 8)
            let center = Self.center(for: anchor, in: area.size, diameter: diameter)
            ZStack {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: close)
                    .accessibilityHidden(true)
                ZStack {
                    surface
                    switch ring {
                    case .tools:
                        ForEach(Array(tools.enumerated()), id: \.element) { index, item in
                            button(item.rawValue.capitalized, symbol: item.symbol(for: penTip),
                                   selected: item == tool, tint: item.selectionTint) {
                                tool = item
                                close()
                            }
                            .position(slot(index, of: 8, diameter: diameter))
                        }
                        button("Stroke width", symbol: "lineweight") { ring = .widths }
                            .position(slot(6, of: 8, diameter: diameter))
                        button("Ink color", symbol: "paintpalette", swatch: pigment) { ring = .colors }
                            .position(slot(7, of: 8, diameter: diameter))
                    case .colors:
                        let choices = brush.quickColors
                        ForEach(Array(choices.enumerated()), id: \.element) { index, color in
                            button(color.label, symbol: "circle.fill", selected: color == pigment, swatch: color) {
                                pigment = color
                                close()
                            }
                            .position(slot(index, of: choices.count + 1, diameter: diameter))
                        }
                        button("All ink colors", symbol: "ellipsis") { inspect(.colors) }
                            .position(slot(choices.count, of: choices.count + 1, diameter: diameter))
                    case .widths:
                        ForEach(Array(PenWidth.allCases.enumerated()), id: \.element) { index, width in
                            let value = width.value(for: brush)
                            button(width.label, symbol: "circle.fill", selected: value == nib, dot: CGFloat(6 + index * 5)) {
                                nib = value
                                close()
                            }
                            .position(slot(index, of: 4, diameter: diameter))
                        }
                        button("Brush options", symbol: "slider.horizontal.3") { inspect(.attributes) }
                            .position(slot(3, of: 4, diameter: diameter))
                    }
                    Button {
                        if ring == .tools { close() } else { ring = .tools }
                    } label: {
                        Image(systemName: ring == .tools ? "xmark" : "chevron.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(FolioStyle.sheet, in: Circle())
                            .overlay { Circle().strokeBorder(FolioStyle.line) }
                    }
                    .accessibilityLabel(ring == .tools ? "Close toolkit" : "Back to tools")
                }
                .frame(width: diameter, height: diameter)
                .buttonStyle(.plain)
                .foregroundStyle(FolioStyle.ink)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Pencil toolkit")
                .accessibilityIdentifier("pencilWheel")
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape, close)
                .position(center)
            }
        }
    }

    // Keep every target inside the editor when the tip hovers near an edge.
    nonisolated static func center(for anchor: UnitPoint, in size: CGSize, diameter: CGFloat) -> CGPoint {
        func coordinate(_ unit: CGFloat, length: CGFloat) -> CGFloat {
            let margin = min(length / 2, diameter / 2 + 4)
            return min(max(unit * length, margin), length - margin)
        }
        return CGPoint(x: coordinate(anchor.x, length: size.width), y: coordinate(anchor.y, length: size.height))
    }

    private func slot(_ index: Int, of count: Int, diameter: CGFloat) -> CGPoint {
        let angle = CGFloat(index) / CGFloat(count) * 2 * .pi - .pi / 2
        let radius = diameter / 2 - 28
        return CGPoint(x: diameter / 2 + cos(angle) * radius, y: diameter / 2 + sin(angle) * radius)
    }

    @ViewBuilder private var surface: some View {
        // Keep the writing visible through the opening beneath the Pencil tip.
        let rim = Circle().inset(by: 27).stroke(style: StrokeStyle(lineWidth: 54))
        if opaque {
            rim.fill(FolioStyle.sheet).shadow(color: .black.opacity(0.15), radius: 3, y: 2)
        } else if #available(iOS 26, *) {
            Color.clear.glassEffect(.regular, in: rim)
        } else {
            rim.fill(.regularMaterial).shadow(color: .black.opacity(0.15), radius: 3, y: 2)
        }
    }

    private func button(_ label: String, symbol: String, selected: Bool = false,
                        tint: Color = FolioStyle.blush, swatch: Pigment? = nil, dot: CGFloat? = nil,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if selected {
                    Circle().fill(tint)
                        .overlay { Circle().strokeBorder(FolioStyle.ink.opacity(0.55)) }
                }
                if let swatch {
                    Circle().fill(Color(cgColor: swatch.color))
                        .overlay { Circle().strokeBorder(FolioStyle.ink.opacity(0.4)) }
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: symbol).font(.system(size: dot ?? 20, weight: .medium))
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("wheel-" + label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
