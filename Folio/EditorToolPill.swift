import SwiftUI

struct EditorToolPill: View {
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @Binding var penTip: InkPenTip
    @Binding var zoom: CGFloat
    @Binding var stock: Stock
    @Binding var scrolling: PageScrolling
    let isPDF: Bool
    let supportsEndlessPaper: Bool
    let pencilSetting: Binding<Bool>?
    @Binding var pencilPalette: PencilPaletteRequest?
    @Binding var automaticMath: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var showsInspector = false

    var body: some View {
        VStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                row(labelled: true).fixedSize(horizontal: true, vertical: false)
                row(labelled: false).fixedSize(horizontal: true, vertical: false)
                ScrollView(.horizontal) { row(labelled: false) }
                    .scrollIndicators(.hidden)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .modifier(PillSurface(opaque: reduceTransparency))
            .padding(.horizontal, 8)

            if offersQuickStrip && tool.isInkTool {
                QuickInkStrip(tool: tool, pigment: $pigment, nib: $nib)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .popover(isPresented: $showsInspector, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(tool.brushName + " options").font(FolioStyle.display(23))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { showsInspector = false }
                        .accessibilityIdentifier("doneInkOptions")
                }
                InkInspector(tool: tool, pigment: $pigment, nib: $nib, penTip: $penTip)
            }
            .padding(16)
            .frame(idealWidth: 292, maxWidth: 320)
            .foregroundStyle(FolioStyle.ink)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("brushInspector")
            .presentationCompactAdaptation(.popover)
            .presentationBackground(FolioStyle.sheet)
        }
    }

    private var offersQuickStrip: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        true
        #endif
    }

    private func row(labelled: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases, id: \.self) { item in
                let title = item.rawValue.capitalized
                let selected = tool == item
                Button {
                    if selected && item.isInkTool {
                        showsInspector = true
                    } else {
                        tool = item
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.symbol(for: penTip))
                            .font(.system(size: 17, weight: selected ? .semibold : .medium))
                        if labelled {
                            Text(title)
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, labelled ? 12 : 0)
                    .frame(minWidth: 38, minHeight: 36)
                    .background {
                        if selected {
                            Capsule()
                                .fill(item.selectionTint)
                                .overlay { Capsule().strokeBorder(FolioStyle.ink.opacity(0.65), lineWidth: 1) }
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(title)
                .accessibilityHint(selected && item.isInkTool ? "Opens brush options" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(title)
            }

            Capsule()
                .fill(FolioStyle.ink.opacity(0.22))
                .frame(width: 1, height: 20)
                .padding(.horizontal, 4)
                .accessibilityHidden(true)

            if tool.isInkTool {
                Button { showsInspector = true } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(cgColor: pigment.color))
                            .overlay { Circle().strokeBorder(FolioStyle.ink.opacity(0.4), lineWidth: 1) }
                            .frame(width: labelled ? 16 : 12, height: labelled ? 16 : 12)
                        Text(inkWidthLabel(nib))
                            .font(.system(.caption, design: .rounded).weight(.semibold)).monospacedDigit()
                        if labelled {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, labelled ? 6 : 0)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(tool.brushName + " options")
                .accessibilityValue("\(pigment.label), \(inkWidthLabel(nib))")
                .accessibilityIdentifier("brushOptions")
                .help(tool.brushName + " options")
            }

            #if os(iOS)
            if pencilSetting != nil {
                Button {
                    pencilPalette = PencilPaletteRequest(kind: .tools, anchor: .center)
                } label: {
                    Image(systemName: "circle.hexagongrid")
                        .font(.system(size: 17, weight: .medium))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Pencil toolkit")
                .help("Open the circular Pencil toolkit")
            }
            #endif

            Menu {
                #if os(iOS)
                if let pencilSetting {
                    Toggle("Write with Apple Pencil", systemImage: "applepencil", isOn: pencilSetting)
                        .disabled(UIPencilInteraction.prefersPencilOnlyDrawing)
                }
                #endif
                Toggle("Automatic math suggestions", systemImage: "equal.circle", isOn: $automaticMath)
                Picker("Scrolling", selection: $scrolling) {
                    ForEach(PageScrolling.allCases.filter { supportsEndlessPaper || ($0 != .endless && $0 != .canvas) }) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                Picker("Page zoom", selection: $zoom) {
                    Text("Fit width").tag(CGFloat(1))
                    Text("150%").tag(CGFloat(1.5))
                    Text("200%").tag(CGFloat(2))
                    if ![1, 1.5, 2].contains(zoom) {
                        Text(Double(zoom).formatted(.percent.precision(.fractionLength(0)))).tag(zoom)
                    }
                }
                Picker("Paper", selection: $stock) {
                    ForEach(Stock.allCases) { paper in
                        Text(paper.label).tag(paper)
                    }
                }
                .disabled(isPDF)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Page settings")
            .help("Paper and zoom")
        }
        .foregroundStyle(FolioStyle.ink)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
    }
}

private struct PillSurface: ViewModifier {
    let opaque: Bool

    func body(content: Content) -> some View {
        if opaque {
            content
                .background(FolioStyle.sheet, in: Capsule())
                .overlay { Capsule().strokeBorder(FolioStyle.line) }
        } else if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(FolioStyle.line) }
                .shadow(color: FolioStyle.ink.opacity(0.12), radius: 4, y: 2)
        }
    }
}

extension Tool {
    var selectionTint: Color {
        switch self {
        case .hand: FolioStyle.sky
        case .pen: FolioStyle.blush
        case .highlight: FolioStyle.butter
        case .erase: FolioStyle.mint
        case .text: FolioStyle.lavender
        case .lasso: FolioStyle.sky
        }
    }
}
