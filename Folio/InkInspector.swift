import SwiftUI

struct InkInspector: View {
    let tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @Binding var penTip: InkPenTip
    var colorsOnly = false
    var pickedColor: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            if tool == .pen && !colorsOnly {
                sectionTitle("Tip")
                HStack(spacing: 4) {
                    ForEach(InkPenTip.allCases, id: \.self) { tip in
                        Button {
                            penTip = tip
                        } label: {
                            Text(tip.title)
                                .font(.system(.subheadline, design: .rounded).weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(tip == penTip ? FolioStyle.blush : .clear, in: Capsule())
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("inkTip-" + tip.rawValue)
                        .accessibilityAddTraits(tip == penTip ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(FolioStyle.cream, in: Capsule())
            }
            #endif

            HStack {
                sectionTitle("Color")
                Spacer()
                Text(pigment.label)
                    .foregroundStyle(FolioStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                CustomInkColors(tool: tool, pigment: $pigment, showsRemembered: true, slot: 40)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 5), spacing: 1) {
                ForEach(tool.colors, id: \.self) { color in
                    InkSwatch(color: color, selected: color == pigment, slot: 44) {
                        pigment = color
                        pickedColor?()
                    }
                    .accessibilityIdentifier("inkColor-" + color.rawValue)
                }
            }

            if !colorsOnly {
                HStack {
                    sectionTitle("Width")
                    Spacer()
                    Text(inkWidthLabel(nib)).monospacedDigit().foregroundStyle(FolioStyle.muted)
                }
                HStack(spacing: 4) {
                    ForEach(PenWidth.allCases, id: \.self) { size in
                        InkWidthChoice(size: size, tool: tool, nib: $nib, labelled: true, slot: 44)
                            .accessibilityIdentifier("inkWidth-" + size.label.lowercased())
                    }
                }
                Slider(value: $nib, in: PenWidth.range(for: tool), step: tool == .highlight ? 1 : 0.1) {
                    Text("Stroke width")
                }
                .tint(FolioStyle.accent)
                .accessibilityValue(inkWidthLabel(nib))
                .accessibilityIdentifier("inkWidthSlider")
            }
        }
        .font(.system(.subheadline, design: .rounded))
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
    }
}

struct QuickInkStrip: View {
    let tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat

    var body: some View {
        ViewThatFits(in: .horizontal) {
            choices(slot: 44)
            choices(slot: 36)
            ScrollView(.horizontal) { choices(slot: 36) }
                .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 5)
        .background(FolioStyle.sheet, in: Capsule())
        .overlay { Capsule().strokeBorder(FolioStyle.line) }
        .padding(.horizontal, 6)
        .font(.system(.caption, design: .rounded))
        .buttonStyle(.plain)
    }

    private func choices(slot: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(tool.quickColors, id: \.self) { color in
                InkSwatch(color: color, selected: color == pigment, slot: slot) { pigment = color }
                    .accessibilityIdentifier("quickInk-" + color.rawValue)
            }
            CustomInkColors(tool: tool, pigment: $pigment, showsRemembered: false, slot: slot)
            Rectangle().fill(FolioStyle.line).frame(width: 1, height: 17).padding(.horizontal, 4)
            ForEach(PenWidth.allCases, id: \.self) { size in
                InkWidthChoice(size: size, tool: tool, nib: $nib, labelled: false, slot: slot)
                    .accessibilityIdentifier("quickWidth-" + size.label.lowercased())
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct CustomInkColors: View {
    let tool: Tool
    @Binding var pigment: Pigment
    let showsRemembered: Bool
    let slot: CGFloat

    @AppStorage("folio.pen.lastCustomColor") private var lastPen = ""
    @AppStorage("folio.marker.lastCustomColor") private var lastMarker = ""

    private var customSwatch: Pigment? {
        if pigment.isCustom { return pigment }
        return Pigment(rawValue: tool == .highlight ? lastMarker : lastPen)
    }

    private var pickerColor: Binding<CGColor> {
        Binding(get: { (customSwatch ?? pigment).color }, set: { value in
            guard let chosen = Pigment(customColor: value) else { return }
            if tool == .highlight { lastMarker = chosen.rawValue }
            else { lastPen = chosen.rawValue }
            pigment = chosen
        })
    }

    var body: some View {
        if let swatch = customSwatch, showsRemembered || pigment == swatch {
            InkSwatch(color: swatch, selected: pigment == swatch, slot: slot) { pigment = swatch }
                .accessibilityIdentifier((showsRemembered ? "inkColor-" : "quickInk-") + swatch.rawValue)
        }
        ColorPicker("Add custom ink color", selection: pickerColor, supportsOpacity: false)
            .labelsHidden()
            .overlay {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(FolioStyle.ink)
                    .padding(2)
                    .background(FolioStyle.sheet, in: Circle())
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: slot, height: 44)
            .accessibilityLabel("Add custom ink color")
            .accessibilityIdentifier(showsRemembered ? "customInkPicker" : "quickCustomInkPicker")
            .help("Add custom ink color")
    }
}

private struct InkSwatch: View {
    let color: Pigment
    let selected: Bool
    let slot: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if selected {
                    Circle().strokeBorder(FolioStyle.ink, lineWidth: 1.8)
                        .frame(width: 29, height: 29)
                }
                Circle().fill(Color(cgColor: color.color))
                    .overlay { Circle().strokeBorder(FolioStyle.ink.opacity(0.28), lineWidth: 0.8) }
                    .frame(width: 22, height: 22)
            }
            .frame(width: slot, height: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(color.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(color.label)
    }
}

private struct InkWidthChoice: View {
    let size: PenWidth
    let tool: Tool
    @Binding var nib: CGFloat
    let labelled: Bool
    let slot: CGFloat

    var body: some View {
        let width = size.value(for: tool)
        let selected = abs(nib - width) < 0.01
        Button {
            nib = width
        } label: {
            Group {
                if labelled {
                    HStack(spacing: 5) {
                        dot
                        Text(size.label).font(.system(.caption, design: .rounded).weight(.medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 38)
                } else {
                    dot.frame(width: 28, height: 28)
                }
            }
            .background(selected ? tool.selectionTint : .clear, in: Capsule())
            .overlay { if selected { Capsule().strokeBorder(FolioStyle.ink.opacity(0.65), lineWidth: 1) } }
            .frame(minWidth: slot, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(size.label), \(inkWidthLabel(width))")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(size.label), \(inkWidthLabel(width))")
    }

    private var dot: some View {
        let diameter = size.rawValue * 1.6 + 2.5
        return Circle().fill(FolioStyle.ink).frame(width: diameter, height: diameter)
    }
}

func inkWidthLabel(_ width: CGFloat) -> String {
    "\(Double(width).formatted(.number.precision(.fractionLength(0...1)))) pt"
}
