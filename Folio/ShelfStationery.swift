import SwiftUI

struct FolioWordmark: View {
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            Text("Folio")
                .font(FolioStyle.display(37))
                .foregroundStyle(FolioStyle.ink)
                .overlay(alignment: .bottom) {
                    Canvas { ctx, size in
                        var stroke = Path()
                        stroke.move(to: CGPoint(x: 2, y: 6))
                        stroke.addQuadCurve(to: CGPoint(x: size.width - 2, y: 3),
                                            control: CGPoint(x: size.width * 0.57, y: -1))
                        ctx.stroke(stroke, with: .color(FolioStyle.coral),
                                   style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    }.frame(height: 8).offset(y: 3).accessibilityHidden(true)
                }
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FolioStyle.accent).rotationEffect(.degrees(8))
                .accessibilityHidden(true)
        }.padding(.bottom, 5)
    }
}

private struct PaperSwatch: View {
    let stock: Stock

    private var color: Color {
        switch stock {
        case .plain: FolioStyle.butter
        case .ruled: FolioStyle.blush
        case .grid: FolioStyle.mint
        case .dots: FolioStyle.lavender
        case .midnight: FolioStyle.sky
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(color)
            Canvas { context, size in
                let stroke = GraphicsContext.Shading.color(stock == .midnight ? FolioStyle.sky : FolioStyle.muted.opacity(0.56))
                var lines = Path()
                if stock == .ruled || stock == .grid {
                    for y in stride(from: 5.0, to: size.height, by: 5) {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                if stock == .grid {
                    for x in stride(from: 5.0, to: size.width, by: 5) {
                        lines.move(to: CGPoint(x: x, y: 0))
                        lines.addLine(to: CGPoint(x: x, y: size.height))
                    }
                }
                if stock == .dots || stock == .midnight {
                    for x in stride(from: 4.0, to: size.width, by: 5) {
                        for y in stride(from: 4.0, to: size.height, by: 5) {
                            lines.addEllipse(in: CGRect(x: x, y: y, width: 1.1, height: 1.1))
                        }
                    }
                    context.fill(lines, with: stroke)
                } else { context.stroke(lines, with: stroke, lineWidth: 0.65) }
            }
            .frame(width: 30, height: 29)
            .background(stock == .midnight ? FolioStyle.ink : FolioStyle.sheet)
            .overlay { Rectangle().strokeBorder(FolioStyle.ink.opacity(0.62), lineWidth: 0.8) }
            .overlay(alignment: .top) {
                FolioTape().fill(color).frame(width: 13, height: 5)
                    .rotationEffect(.degrees(-7)).offset(y: -2)
            }
            .rotationEffect(.degrees(stock == .grid || stock == .plain ? -6 : 5))
        }
        .accessibilityHidden(true)
    }
}

struct PaperOptions: View {
    @Environment(\.dynamicTypeSize) private var textSize
    var selected: Stock?
    let choose: (Stock) -> Void

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 2 : 4)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(Stock.allCases) { paper in
                let isChosen = selected == paper
                Button { choose(paper) } label: {
                    VStack(spacing: 6) {
                        PaperSwatch(stock: paper)
                            .frame(height: 42)
                            .overlay {
                                if isChosen {
                                    RoundedRectangle(cornerRadius: 9)
                                        .strokeBorder(FolioStyle.ink, lineWidth: 2)
                                }
                            }
                        Text(paper.label).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(FolioStyle.ink).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("paper-" + paper.rawValue)
                .accessibilityLabel(selected == nil ? "New notebook with \(paper.label.lowercased()) paper" : "\(paper.label) paper")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

struct NewBook: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var editingTitle: Bool
    @State private var title = ""
    @State private var cover = Cover.fern
    @State private var stock: Stock
    let save: (String, Cover, Stock) -> Void

    init(stock: Stock, save: @escaping (String, Cover, Stock) -> Void) {
        _stock = State(initialValue: stock)
        self.save = save
    }

    private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Cancel") { dismiss() }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .frame(minHeight: 44)
                Spacer()
                Button { save(title, cover, stock) } label: {
                    Text("Create").font(.subheadline.bold())
                        .padding(.horizontal, 20).frame(minHeight: 38)
                        .background(FolioStyle.blush, in: Capsule())
                        .overlay { Capsule().strokeBorder(FolioStyle.ink.opacity(0.3)) }
                }
                .buttonStyle(.plain).keyboardShortcut(.defaultAction).disabled(!canSave)
                .opacity(canSave ? 1 : 0.55)
            }
            .padding(.horizontal, 22).padding(.vertical, 8)
            .background(FolioStyle.sheet)
            Divider().overlay(FolioStyle.line)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("New notebook")
                        .font(FolioStyle.display(33))
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Title").font(.headline)
                        HStack {
                            Image(systemName: "pencil").foregroundStyle(FolioStyle.muted)
                            TextField("Notebook title", text: $title).textFieldStyle(.plain)
                                .accessibilityIdentifier("notebookTitle").focused($editingTitle)
                                .onSubmit { if canSave { save(title, cover, stock) } }
                        }
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 10))
                        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(FolioStyle.line) }
                    }
                    VStack(alignment: .leading, spacing: 11) {
                        Label("Cover", systemImage: "book.closed").font(.headline)
                        coverOptions
                    }
                    VStack(alignment: .leading, spacing: 11) {
                        Label("Paper", systemImage: "square.stack.3d.up").font(.headline)
                        PaperOptions(selected: stock) { stock = $0 }
                    }
                }
                .padding(22).frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(FolioStyle.cream)
        .foregroundStyle(FolioStyle.ink)
        .environment(\.colorScheme, .light)
        #if os(macOS)
        .frame(minWidth: 395, idealWidth: 460, minHeight: 460, idealHeight: 490)
        .onAppear { editingTitle = true }
        #else
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var coverOptions: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(Cover.allCases) { option in
                let isChosen = cover == option
                Button { cover = option } label: {
                    VStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            FolioSticker(cover: option)
                                .padding(8)
                                .frame(maxWidth: .infinity).frame(height: 60)
                                .background(option.tint, in: RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(isChosen ? FolioStyle.ink : FolioStyle.line, lineWidth: isChosen ? 2 : 1)
                                }
                            if isChosen {
                                Image(systemName: "checkmark.circle.fill").font(.caption)
                                    .foregroundStyle(FolioStyle.sheet, FolioStyle.ink).padding(4)
                            }
                        }
                        Text(option.label).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(FolioStyle.ink).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(option.label + " cover")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}
