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
    @State private var pencilPalette: PencilPaletteRequest?
    private var inkPreferences = InkPreferences()
    #if os(iOS)
    @AppStorage("pencilOnlyWriting") private var pencilOnlyWriting = false
    @State private var systemPencilOnly = UIPencilInteraction.prefersPencilOnlyDrawing
    @Environment(\.scenePhase) private var scenePhase
    #endif

    private var pencilWriting: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad && (pencilOnlyWriting || systemPencilOnly)
        #else
        false
        #endif
    }

    private var pencilSetting: Binding<Bool>? {
        #if os(iOS)
        guard UIDevice.current.userInterfaceIdiom == .pad else { return nil }
        return Binding(get: { pencilWriting }, set: { pencilOnlyWriting = $0 })
        #else
        nil
        #endif
    }

    @State private var zoom: CGFloat = 1
    @State private var draft: Mark?
    @State private var selectedInk: Set<UUID> = []
    @State private var erasures: Set<UUID> = []
    @State private var undoStack: [Leaf] = []
    @State private var redoStack: [Leaf] = []
    @State private var activeText: PageText?
    @State private var typedInSession = false
    @State private var textIsFull = false

    private var page: Leaf { book.pages[pageIndex] }

    private var pigment: Binding<Pigment> {
        inkPreferences.pigment(for: tool, darkPaper: page.stock == .midnight && page.pdfPage == nil)
    }
    private var nib: Binding<CGFloat> { inkPreferences.width(for: tool) }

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
                        canvas
                            .clipped()
                            .contentShape(Rectangle())
                            .folioPencilShortcuts(request: $pencilPalette, tool: $tool, pigment: pigment, nib: nib, penTip: inkPreferences.penTip)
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
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { systemPencilOnly = UIPencilInteraction.prefersPencilOnlyDrawing }
        }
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
        .onChange(of: tool) { _, _ in
            finish(true)
            selectedInk.removeAll()
            endText()
        }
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
                            PagePreview(page: leaf, source: leaf.pdfPage.flatMap { source?.page(at: $0) }, thumbnail: true)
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

    private var paperStock: Binding<Stock> {
        Binding(get: { page.stock }, set: { stock in
            var next = page
            next.stock = stock
            commit(next)
        })
    }

    private var canvas: some View {
        GeometryReader { area in
            let width = max(40, min(area.size.width - 28, 760)) * zoom
            let height = width * page.size.height / page.size.width
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    let visible = visiblePage
                    let background = page.pdfPage.flatMap { source?.page(at: $0) }
                    #if os(iOS)
                    WritingPage(page: visible, source: background)
                    NativeInkCanvas(pageID: page.id, pageSize: page.size, scale: width / page.size.width,
                                    pencilOnly: pencilWriting, tool: tool, pigment: pigment.wrappedValue,
                                    nib: nib.wrappedValue, penTip: inkPreferences.penTip.wrappedValue,
                                    onCommit: addNativeMark)
                        .id(page.id)
                        .modifier(DrawingSurface(page: page))
                        .allowsHitTesting(tool.isInkTool)
                        .accessibilityHidden(!tool.isInkTool)
                    #else
                    PagePreview(page: visible, draft: draft, source: background)
                    #endif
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
                    } else if tool == .lasso {
                        InkLasso(marks: page.ink ?? [], pageSize: page.size, scale: width / page.size.width,
                                 pencilOnly: pencilWriting, selected: $selectedInk, move: moveSelection)
                            .id(page.id)
                    } else if tool == .erase {
                        pointInput(width: width)
                    }
                    #if os(macOS)
                    if tool.isInkTool { pointInput(width: width) }
                    #endif
                }.frame(width: width, height: height)
                    .overlay { Rectangle().strokeBorder(FolioStyle.line, lineWidth: 0.7).allowsHitTesting(false) }
                    .background {
                        Rectangle().fill(.white).shadow(color: FolioStyle.ink.opacity(0.13), radius: 3, y: 2)
                    }
                    .padding(14).frame(minWidth: area.size.width)
                    #if os(iOS)
                    .background {
                        if pencilWriting && tool != .text && tool != .hand {
                            PencilPagePan { direction in
                                let next = pageIndex + direction
                                guard book.pages.indices.contains(next) else { return false }
                                select(next)
                                return true
                            }
                        }
                    }
                    #endif
            }
                .scrollDisabled(!pencilWriting && tool != .hand && tool != .text)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        EditorToolPill(tool: $tool, pigment: pigment, nib: nib, penTip: inkPreferences.penTip,
                                       zoom: $zoom, stock: paperStock, isPDF: page.pdfPage != nil, pencilSetting: pencilSetting, pencilPalette: $pencilPalette)
                        if tool == .text { textInstructions }
                        if tool == .lasso { selectionControls }
                    }
                }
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
        return InlineTextInput(value: block.text, scale: scale, ink: page.textInk, accept: { value in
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

    private func pointInput(width: CGFloat) -> some View {
        InkInput(pencilOnly: pencilWriting, move: { sample($0, scale: page.size.width / width) }, finish: finish)
            .id(tool)
            .modifier(DrawingSurface(page: page))
    }

    private func sample(_ samples: [InkSample], scale: CGFloat) {
        if tool == .erase {
            let points = samples.map { $0.pagePoint(scale: scale) }
            for mark in page.ink ?? [] where mark.hits(any: points) {
                erasures.insert(mark.id)
            }
        } else if tool.isInkTool {
            if draft == nil {
                draft = Mark(points: [], pigment: pigment.wrappedValue, width: nib.wrappedValue, highlighted: tool == .highlight)
            }
            draft?.append(samples, scale: scale)
        }
    }

    private func addNativeMark(to pageID: UUID, mark: Mark) {
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        var leaf = book.pages[index]
        if leaf.ink == nil { leaf.ink = [] }
        leaf.ink?.append(mark)
        if index == pageIndex { commit(leaf) } else { book.pages[index] = leaf }
    }

    private var selectionControls: some View {
        HStack {
            if selectedInk.isEmpty {
                Text("Circle or tap handwriting to select it.")
            } else {
                Text("\(selectedInk.count) selected")
                Spacer()
                Button("Deselect") { selectedInk.removeAll() }
                Button("Delete", role: .destructive) {
                    var next = page
                    next.ink?.removeAll { selectedInk.contains($0.id) }
                    selectedInk.removeAll()
                    commit(next)
                }
                .accessibilityLabel("Delete selected ink")
            }
        }
        .font(.system(.caption, design: .rounded).weight(.medium))
        .padding(.horizontal, 12).frame(minHeight: 32)
        .background(FolioStyle.sky.opacity(0.7), in: Capsule())
    }

    private func moveSelection(_ offset: CGSize) {
        guard offset != .zero, !selectedInk.isEmpty else { return }
        var next = page
        next.ink = next.ink?.map { selectedInk.contains($0.id) ? $0.translated(by: offset) : $0 }
        commit(next)
    }

    private func finish(_ accepted: Bool) {
        defer {
            draft = nil
            erasures = []
        }
        guard accepted else { return }
        var next = page
        if !erasures.isEmpty {
            next.ink?.removeAll { erasures.contains($0.id) }
        } else if let draft, !draft.points.isEmpty {
            if next.ink == nil { next.ink = [] }
            next.ink?.append(draft)
        } else {
            return
        }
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
        selectedInk.removeAll()
        redoStack.append(page)
        book.pages[pageIndex] = previous
    }
    private func redo() {
        guard let next = redoStack.popLast() else { return }
        endText()
        selectedInk.removeAll()
        undoStack.append(page)
        book.pages[pageIndex] = next
    }
    private func select(_ index: Int) {
        guard book.pages.indices.contains(index), index != pageIndex else { return }
        endText()
        pageIndex = index
        draft = nil
        selectedInk.removeAll()
        erasures = []
        undoStack = []
        redoStack = []
    }
    private func appendPage() {
        book.pages.append(Leaf(stock: page.stock))
        select(book.pages.count - 1)
    }
}

private struct DrawingSurface: ViewModifier {
    let page: Leaf

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Drawing surface, \(page.ink?.count ?? 0) \(page.ink?.count == 1 ? "stroke" : "strokes")")
            .accessibilityIdentifier("pageCanvas")
            .accessibilityValue(page.pdfPage == nil ? "\(page.stock.label) paper" : "PDF page")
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
