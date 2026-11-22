import SwiftUI
import UniformTypeIdentifiers

struct Editor: View {
    @Binding var book: Book
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @State private var source: CGPDFDocument?
    @State private var exportFile: PDFFile?
    @State private var choosingDestination = false
    @State private var exporting = false
    @State private var pageIndex = 0
    @State private var tool = Tool.pen
    @State private var pigment = Pigment.graphite
    @State private var nib: CGFloat = 2.5
    @State private var zoom: CGFloat = 1
    @State private var draft: Mark?
    @State private var erasures: Set<UUID> = []
    @State private var undoStack: [Leaf] = []
    @State private var redoStack: [Leaf] = []
    @State private var activeText: PageText?
    @State private var typedInSession = false
    @State private var textIsFull = false

    private var page: Leaf { book.pages[pageIndex] }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 740
            VStack(spacing: 0) {
                titleBand(wide: wide)
                HStack(spacing: 0) {
                    if wide {
                        pageRail.frame(width: 144)
                        Rectangle().fill(FolioStyle.line).frame(width: 1)
                    }
                    VStack(spacing: 0) {
                        if let link = book.link { LinkedPDFBar(id: book.id, link: link) }
                        tools(labelled: proxy.size.width >= 850)
                        if tool == .text { textInstructions }
                        canvas
                            .clipped()
                            .contentShape(Rectangle())
                            .folioPencilShortcuts(tool: $tool, pigment: $pigment, nib: $nib)
                        pageControls(compact: proxy.size.width < 365)
                            .zIndex(1)
                    }
                }
            }
        }
        .foregroundStyle(FolioStyle.ink)
        .background(FolioStyle.cream)
        .navigationTitle("Folio")
        .navigationBarBackButtonHidden(true)
        #if os(iOS)
        // Keep the edge of the drawing surface available for pen strokes.
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            if book.pages.contains(where: { $0.pdfPage != nil }) {
                source = CGPDFDocument(library.sourceURL(for: book.id) as CFURL)
                if source == nil { library.problem = PDFIssue.missingSource.localizedDescription }
            }
        }
        .fileExporter(isPresented: $choosingDestination, document: exportFile, contentType: .pdf, defaultFilename: book.title) { result in
            exportFile = nil
            if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError { library.problem = error.localizedDescription }
        }
        .onChange(of: tool) { _, _ in endText() }
    }

    private func titleBand(wide: Bool) -> some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.backward")
                    if wide { Text("Notebooks") }
                }.padding(.horizontal, 12).frame(minWidth: 42, minHeight: 36)
            }
            .accessibilityLabel("Notebooks")
            .help("Back to notebooks")
            .buttonStyle(EditorPaperButton(color: FolioStyle.sheet))
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            Text(book.title)
                .font(FolioStyle.display(wide ? 25 : 21))
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 20).padding(.vertical, 5)
                .background { FolioTape().fill(book.cover.tint).rotationEffect(.degrees(-1.5)) }
                .accessibilityAddTraits(.isHeader)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Button {
                Task {
                    exporting = true
                    defer { exporting = false }
                    do {
                        exportFile = try await PDFExchange.export(book, sourceURL: library.sourceURL(for: book.id))
                        choosingDestination = true
                    } catch { library.problem = error.localizedDescription }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                    if wide { Text("Export PDF") }
                }.padding(.horizontal, 12).frame(minWidth: 42, minHeight: 36)
            }.disabled(exporting).accessibilityLabel("Export PDF").help("Export PDF")
                .buttonStyle(EditorPaperButton(color: FolioStyle.sheet))
                .fixedSize(horizontal: true, vertical: false)
                .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .padding(.horizontal, wide ? 22 : 12).padding(.vertical, 8)
        .background(FolioStyle.cream.overlay { FolioGrid(spacing: 12) })
        .overlay(alignment: .bottom) { Rectangle().fill(FolioStyle.line).frame(height: 1) }
    }

    private var pageRail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Pages").font(FolioStyle.display(22))
                    Spacer()
                    Image(systemName: "rectangle.stack").font(.callout)
                }.padding(.horizontal, 4)
                ForEach(Array(book.pages.enumerated()), id: \.element.id) { index, leaf in
                    let selected = pageIndex == index
                    Button { select(index) } label: {
                        VStack(spacing: 8) {
                            PagePreview(page: leaf, source: leaf.pdfPage.flatMap { source?.page(at: $0) })
                                .frame(width: 74, height: 90)
                            HStack(spacing: 5) {
                                if selected { Image(systemName: "bookmark.fill").font(.caption2) }
                                Text("Page \(index + 1)").font(.system(.caption, design: .rounded).weight(.semibold))
                            }
                        }
                        .padding(.vertical, 10).frame(maxWidth: .infinity)
                        .background(selected ? FolioStyle.butter : FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? FolioStyle.ink : FolioStyle.line, lineWidth: selected ? 1.3 : 1) }
                    }.buttonStyle(.plain).accessibilityLabel("Page \(index + 1)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(14)
        }
        .background(FolioStyle.cream)
    }

    private var textInstructions: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.cursor").accessibilityHidden(true)
            #if os(macOS)
            let placement = "Click the page to type or edit text."
            #else
            let placement = "Tap the page to type or edit text."
            #endif
            Text(textIsFull ? "This text fills the available space. Add a page to continue." :
                 (activeText == nil ? placement : "Editing text on page"))
            Spacer(minLength: 0)
            if activeText != nil {
                Button { endText() } label: {
                    Text("Done").padding(.horizontal, 8).frame(minHeight: 32)
                }
                    .accessibilityIdentifier("finishTyping")
                    .buttonStyle(.plain).fontWeight(.bold)
            }
        }
        .font(.system(.caption, design: .rounded))
        .padding(.horizontal, 14).frame(minHeight: 32)
        .background(FolioStyle.lavender.opacity(0.5))
    }

    private func tools(labelled: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases, id: \.self) { item in
                    Button { tool = item } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 17, weight: .medium, design: .rounded))
                            if labelled { Text(item.rawValue.capitalized).font(.system(.caption, design: .rounded).weight(.semibold)) }
                        }
                        .padding(.horizontal, labelled ? 9 : 0)
                        .frame(minWidth: 36, minHeight: 34)
                        .background(tool == item ? item.tabColor : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .overlay {
                            if tool == item { RoundedRectangle(cornerRadius: 9).strokeBorder(FolioStyle.ink, lineWidth: 1.2) }
                        }
                        .frame(minWidth: 40, minHeight: 40).contentShape(Rectangle())
                    }
                    .accessibilityLabel(item.rawValue.capitalized)
                    .accessibilityAddTraits(tool == item ? .isSelected : [])
                    .help(item.rawValue.capitalized)
                }
                Rectangle().fill(FolioStyle.line).frame(width: 1, height: 20).padding(.horizontal, 2)
                Menu {
                    Picker("Ink", selection: $pigment) { ForEach(Pigment.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    Picker("Pen width", selection: $nib) { Text("Fine").tag(CGFloat(1.3)); Text("Medium").tag(CGFloat(2.5)); Text("Broad").tag(CGFloat(5)) }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(Color(cgColor: pigment.color)).frame(width: 17, height: 17)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }.frame(minWidth: 40, minHeight: 40)
                }.accessibilityLabel("Ink settings").help("Ink settings")
                Menu {
                    Picker("Page zoom", selection: $zoom) { Text("Fit width").tag(CGFloat(1)); Text("150%").tag(CGFloat(1.5)); Text("200%").tag(CGFloat(2)) }
                    Picker("Paper", selection: Binding(get: { page.stock }, set: { var next = page; next.stock = $0; commit(next) })) {
                        ForEach(Stock.allCases) { Text($0.label).tag($0) }
                    }.disabled(page.pdfPage != nil)
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(minWidth: 36, minHeight: 40)
                }.accessibilityLabel("Page settings").help("Paper and zoom")
            }
            .menuStyle(.button).buttonStyle(.plain)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(FolioStyle.line) }
            .padding(.horizontal, 10).padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity).background(FolioStyle.cream)
    }

    private func pageControls(compact: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { select(pageIndex - 1) } label: {
                    Image(systemName: "chevron.left").frame(width: 31, height: 34)
                }.disabled(pageIndex == 0).accessibilityLabel("Previous page").help("Previous page")
                Text("Page \(pageIndex + 1) of \(book.pages.count)")
                    .font(.system(.caption, design: .rounded).weight(.semibold)).monospacedDigit()
                    .lineLimit(1)
                Button { select(pageIndex + 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 31, height: 34)
                }.disabled(pageIndex + 1 >= book.pages.count).accessibilityLabel("Next page").help("Next page")
            }
            .background(FolioStyle.sheet, in: Capsule())
            .overlay { Capsule().strokeBorder(FolioStyle.line) }
            Spacer(minLength: 4)
            Button { undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 35, height: 40) }
                .disabled(undoStack.isEmpty).keyboardShortcut("z").accessibilityLabel("Undo").help("Undo")
            Button { redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 35, height: 40) }
                .disabled(redoStack.isEmpty).keyboardShortcut("z", modifiers: [.command, .shift]).accessibilityLabel("Redo").help("Redo")
            Spacer(minLength: 4)
            Button { appendPage() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    if !compact { Text("Add page") }
                }.padding(.horizontal, 12).frame(minWidth: 42, minHeight: 34)
            }
            .accessibilityLabel("Add page")
            .buttonStyle(EditorPaperButton(color: FolioStyle.mint))
            .keyboardShortcut("n", modifiers: [.command, .option])
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(FolioStyle.cream)
        .overlay(alignment: .top) { Rectangle().fill(FolioStyle.line).frame(height: 1) }
    }

    private var canvas: some View {
        GeometryReader { area in
            let width = max(40, min(area.size.width - 28, 760)) * zoom
            let height = width * page.size.height / page.size.width
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    PagePreview(page: visiblePage, draft: draft, source: page.pdfPage.flatMap { source?.page(at: $0) })
                    if tool == .text {
                        let scale = width / page.size.width
                        ZStack(alignment: .topLeading) {
                            Color.clear.contentShape(Rectangle())
                                .gesture(SpatialTapGesture().onEnded { tap in
                                    beginText(at: CGPoint(x: tap.location.x / scale, y: tap.location.y / scale))
                                })
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Place text on page").accessibilityIdentifier("textCanvas")
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { beginText(at: CGPoint(x: page.textMargin, y: page.textMargin)) }
                            if let selected = activeText {
                                inlineEditor(selected, scale: scale)
                            }
                        }
                    } else if tool != .hand {
                        InkInput(move: { points in sample(points, scale: page.size.width / width) }, finish: finish)
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isImage)
                            .accessibilityLabel("Drawing surface, \(page.ink?.count ?? 0) \(page.ink?.count == 1 ? "stroke" : "strokes")")
                            .accessibilityIdentifier("pageCanvas")
                            .accessibilityValue(page.pdfPage == nil ? "\(page.stock.label) paper" : "PDF page")
                    }
                }.frame(width: width, height: height)
                    .overlay { Rectangle().strokeBorder(FolioStyle.line, lineWidth: 0.7).allowsHitTesting(false) }
                    .shadow(color: FolioStyle.ink.opacity(0.13), radius: 3, y: 2)
                    .padding(14).frame(minWidth: area.size.width)
            }.scrollDisabled(tool != .hand && tool != .text)
                .background(FolioStyle.cream.overlay { FolioGrid() })
        }
    }

    private var visiblePage: Leaf {
        guard !erasures.isEmpty || activeText != nil else { return page }
        var visible = page
        if !erasures.isEmpty { visible.ink?.removeAll { erasures.contains($0.id) } }
        if var active = activeText { active.text = ""; visible.setText(active) }
        return visible
    }

    private func inlineEditor(_ selected: PageText, scale: CGFloat) -> some View {
        let block = page.allText.first { $0.id == selected.id } ?? selected
        let area = page.textArea(for: block)
        let used = page.occupiedArea(for: block)
        return InlineTextInput(value: block.text, scale: scale, accept: { value in
            let fits = Paper.fits(value, in: area)
            textIsFull = !fits
            return fits
        }, changed: { value in
            guard activeText?.id == block.id else { return }
            var changed = block
            changed.text = value
            var next = page
            next.setText(changed)
            if typedInSession { book.pages[pageIndex] = next }
            else { commit(next); typedInSession = true }
        })
        .id(block.id)
        .frame(width: min(area.width, max(56, used.width + 20)) * scale,
               height: min(area.height, used.height + 6) * scale)
        .overlay { Rectangle().strokeBorder(FolioStyle.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).allowsHitTesting(false) }
        .offset(x: area.minX * scale, y: area.minY * scale)
    }

    private func beginText(at point: CGPoint) {
        let block = page.textTarget(at: point)
        if activeText?.id != block.id {
            activeText = PageText(id: block.id, origin: block.origin)
            typedInSession = false
        }
        textIsFull = false
    }

    private func endText() {
        activeText = nil
        typedInSession = false
        textIsFull = false
    }

    private func sample(_ locations: [CGPoint], scale: CGFloat) {
        let points = locations.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        if tool == .erase {
            for mark in page.ink ?? [] where points.contains(where: { mark.hits($0) }) { erasures.insert(mark.id) }
        } else {
            if draft == nil { draft = Mark(points: [], pigment: pigment, width: tool == .highlight ? 16 : nib, highlighted: tool == .highlight) }
            for p in points where draft?.points.last != p { draft?.points.append(p) }
        }
    }

    private func finish(_ accepted: Bool) {
        defer { draft = nil; erasures = [] }
        guard accepted else { return }
        var next = page
        if !erasures.isEmpty { next.ink?.removeAll { erasures.contains($0.id) } }
        else if let draft { if next.ink == nil { next.ink = [] }; next.ink?.append(draft) }
        else { return }
        commit(next)
    }

    private func commit(_ next: Leaf) {
        if undoStack.count >= 60 { undoStack.removeFirst() }
        undoStack.append(page)
        redoStack = []
        book.pages[pageIndex] = next
    }
    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        endText()
        redoStack.append(page)
        book.pages[pageIndex] = previous
    }
    private func redo() {
        guard let next = redoStack.popLast() else { return }
        endText()
        undoStack.append(page)
        book.pages[pageIndex] = next
    }
    private func select(_ index: Int) {
        guard book.pages.indices.contains(index), index != pageIndex else { return }
        endText()
        pageIndex = index
        draft = nil
        erasures = []
        undoStack = []
        redoStack = []
    }
    private func appendPage() {
        book.pages.append(Leaf(stock: page.stock))
        select(book.pages.count - 1)
    }
}

private extension Tool {
    var tabColor: Color {
        switch self {
        case .hand: FolioStyle.sky
        case .pen: FolioStyle.blush
        case .highlight: FolioStyle.butter
        case .erase: FolioStyle.mint
        case .text: FolioStyle.lavender
        }
    }
}

private struct EditorPaperButton: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(color, in: Capsule())
            .overlay { Capsule().strokeBorder(FolioStyle.ink.opacity(0.55), lineWidth: 1) }
            .contentShape(Capsule())
            .shadow(color: FolioStyle.ink.opacity(configuration.isPressed ? 0 : 0.14), radius: 0, y: 1.5)
            .offset(y: configuration.isPressed ? 1 : 0)
    }
}
