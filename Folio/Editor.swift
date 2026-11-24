import SwiftUI
import UniformTypeIdentifiers

private struct MathRefresh: Hashable {
    let pageID: UUID
    let linkID: UUID
    let revision: UUID
}

struct Editor: View {
    @Binding var book: Book
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @State private var source: CGPDFDocument?
    @State private var exportFile: PDFFile?
    @State private var choosingDestination = false
    @State private var exporting = false
    @State private var pageIndex = 0
    @State private var pageJump: UUID?
    @State private var unfilledPaper: [Leaf] = []
    @State private var canvasDrafts: [Leaf] = []
    @State private var canvasWindow = CanvasWindow()
    @State private var canvasCapture: CanvasCapture?
    @State private var canvasJump: CanvasJump?
    @Namespace private var paperViewport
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
    @State private var pageZoomPreview = PageZoomPreview()
    @State private var draft: Mark?
    #if os(macOS)
    @State private var canvasDraftInk: Mark?
    #endif
    @State private var selectedInk: Set<UUID> = []
    @State private var erasures: Set<UUID> = []
    @State private var gesturePage: UUID?
    @State private var selectionPage: UUID?
    @State private var undoStack: [[Leaf]] = []
    @State private var redoStack: [[Leaf]] = []
    @State private var activeText: PageText?
    @State private var textPage: UUID?
    @State private var typedInSession = false
    @State private var textIsFull = false
    @AppStorage("automaticMathSuggestions") private var automaticMath = true
    @State private var mathWork: Task<Void, Never>?
    @State private var mathSuggestion: MathPrompt?
    #if os(iOS)
    @State private var movingPlot: MathRefresh?
    @State private var plotPreview = PlotPreview()
    #endif
    @State private var inspectedPlot: InspectedPlot?
    @State private var mathReview: MathPrompt?
    @State private var solvingSelection = false

    private var draftSheets: [Leaf] {
        switch scrollMode {
        case .endless: unfilledPaper
        case .canvas: canvasDrafts
        default: []
        }
    }

    private var sheetCount: Int { book.pages.count + draftSheets.count }
    private var page: Leaf { sheet(at: pageIndex) }
    private var supportsEndlessPaper: Bool { !book.pages.contains { $0.pdfPage != nil } }

    private var scrollMode: PageScrolling {
        book.scrolling ?? (pencilWriting ? .continuous : .paged)
    }

    private var scrolling: Binding<PageScrolling> {
        Binding(get: { scrollMode }, set: { mode in
            guard mode != scrollMode, library.setScrolling(mode, in: book.id) else { return }
            pageIndex = min(pageIndex, book.pages.count - 1)
        })
    }

    private func sheet(at index: Int) -> Leaf {
        index < book.pages.count ? book.pages[index] : draftSheets[index - book.pages.count]
    }

    private func sheetIndex(id: UUID?) -> Int? {
        guard let id else { return nil }
        return book.pages.firstIndex(where: { $0.id == id })
            ?? draftSheets.firstIndex(where: { $0.id == id }).map { book.pages.count + $0 }
    }

    private var pigment: Binding<Pigment> { pigment(on: page) }

    private func pigment(on leaf: Leaf) -> Binding<Pigment> {
        inkPreferences.pigment(for: tool, darkPaper: leaf.stock == .midnight && leaf.pdfPage == nil)
    }
    private var nib: Binding<CGFloat> { inkPreferences.width(for: tool) }

    private var pendingMath: [MathRefresh] {
        book.pages.flatMap { page in
            (page.mathLinks ?? []).filter { $0.state == .pending }.map {
                MathRefresh(pageID: page.id, linkID: $0.id, revision: $0.revision)
            }
        }
    }

    private func recoverOlderEquations() async {
        for page in book.pages where page.mathLinks == nil && (page.ink ?? []).contains(where: { $0.generatedMath == true }) {
            let links = await page.recoverLegacyMath()
            guard !Task.isCancelled else { return }
            guard !links.isEmpty, let index = book.pages.firstIndex(where: { $0.id == page.id }),
                  book.pages[index].mathLinks == nil else { continue }
            let current = book.pages[index].ink ?? []
            guard current.count == page.ink?.count, zip(current, page.ink ?? []).allSatisfy({
                $0.id == $1.id && $0.points == $1.points
            }) else { continue }
            book.pages[index].mathLinks = links
        }
    }

    private func refreshPendingMath() async {
        let jobs = pendingMath
        guard !jobs.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
        for job in jobs {
            guard !Task.isCancelled, let index = sheetIndex(id: job.pageID),
                  let link = sheet(at: index).mathLinks?.first(where: { $0.id == job.linkID && $0.revision == job.revision }),
                  let row = link.row(in: sheet(at: index)) else { continue }
            let reading = await MathHandwriting.read(row)
            guard !Task.isCancelled, let current = book.pages.firstIndex(where: { $0.id == job.pageID }),
                  book.pages[current].mathLinks?.contains(where: { $0.id == job.linkID && $0.revision == job.revision && $0.state == .pending }) == true
            else { continue }
            var page = book.pages[current]
            page.refreshMath(id: job.linkID, revision: job.revision, reading: reading)
            // Derived ink belongs to the source edit's undo step.
            book.pages[current] = page
        }
    }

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
        .sheet(item: $inspectedPlot) { snapshot in
            PlotInspector(snapshot: snapshot) { limit, center in
                guard let index = sheetIndex(id: snapshot.pageID) else { return false }
                var leaf = sheet(at: index)
                guard leaf.setPlotViewport(limit: limit, center: center, for: snapshot.id, revision: snapshot.revision) else { return false }
                if limit != snapshot.limit || center != snapshot.center { commit(leaf, at: index) }
                return true
            }
        }
        .sheet(item: $mathReview) { prompt in
            let link = book.pages.first { $0.id == prompt.pageID }?.link(for: prompt.row)
            MathReview(input: prompt.input, alternatives: prompt.alternatives, updating: prompt.linkedRevision != nil, limit: link?.plotLimit ?? 10) {
                insertMath($0, for: prompt)
            }
        }
        .onChange(of: tool) { _, _ in
            #if os(iOS)
            movingPlot = nil
            plotPreview.strokes = []
            #endif
            finish(true)
            clearSelection()
            endText()
            cancelMath()
        }
        .onChange(of: automaticMath) { _, _ in cancelMath() }
        .task(id: book.id) { await recoverOlderEquations() }
        .task(id: pendingMath) { await refreshPendingMath() }
        .onDisappear { cancelMath() }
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
            if book.canSyncNotebook && DriveAuthorization.configured != nil {
                DriveNotebookButton(id: book.id, link: book.notebookDrive)
            }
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
                    Text(scrollMode == .endless || scrollMode == .canvas ? "Sections" : "Pages")
                        .font(FolioStyle.display(22))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Image(systemName: "rectangle.stack").font(.callout)
                }.padding(.horizontal, 4)
                ForEach(0..<book.pages.count, id: \.self) { index in
                    let leaf = book.pages[index]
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
            let full = scrollMode == .endless
                ? "This text block is full. Scroll down to continue typing."
                : "This text fills the available space. Add a page to continue."
            Text(textIsFull ? full : (activeText == nil ? placement : "Editing text on page"))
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
            if scrollMode == .endless || scrollMode == .canvas {
                Text(scrollMode.label)
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(FolioStyle.sheet, in: Capsule())
                    .overlay { Capsule().strokeBorder(FolioStyle.line) }
            } else {
                pageStepper
            }
            Spacer(minLength: 4)
            Button { undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 35, height: 40) }
                .disabled(undoStack.isEmpty).keyboardShortcut("z").accessibilityLabel("Undo").help("Undo")
            Button { redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 35, height: 40) }
                .disabled(redoStack.isEmpty).keyboardShortcut("z", modifiers: [.command, .shift]).accessibilityLabel("Redo").help("Redo")
            Spacer(minLength: 4)
            if scrollMode != .endless && scrollMode != .canvas {
                Button { appendPage() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        if !compact { Text("Add page") }
                    }.padding(.horizontal, 12).frame(minWidth: 42, minHeight: 34)
                }
                .accessibilityLabel("Add page")
                .buttonStyle(EditorPaperButton(color: FolioStyle.mint))
                .keyboardShortcut("n", modifiers: [.command, .option])
            } else {
                Spacer(minLength: 42)
            }
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(FolioStyle.cream)
        .overlay(alignment: .top) { Rectangle().fill(FolioStyle.line).frame(height: 1) }
    }

    private var pageStepper: some View {
        HStack(spacing: 0) {
            Button { select(pageIndex - 1) } label: {
                Image(systemName: "chevron.left").frame(width: 31, height: 34)
            }.disabled(pageIndex == 0).accessibilityLabel("Previous page").help("Previous page")
            Text("Page \(pageIndex + 1) of \(sheetCount)")
                .font(.system(.caption, design: .rounded).weight(.semibold)).monospacedDigit()
                .lineLimit(1)
            Button { select(pageIndex + 1) } label: {
                Image(systemName: "chevron.right").frame(width: 31, height: 34)
            }.disabled(pageIndex + 1 >= sheetCount).accessibilityLabel("Next page").help("Next page")
        }
        .background(FolioStyle.sheet, in: Capsule())
        .overlay { Capsule().strokeBorder(FolioStyle.line) }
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
            ScrollViewReader { reader in
                ScrollView([.horizontal, .vertical]) {
                    Group {
                        if scrollMode == .canvas {
                            freeCanvas(width: width, viewport: area.size)
                        } else if scrollMode == .paged {
                            sheet(page, index: pageIndex, width: width)
                        } else {
                            LazyVStack(spacing: scrollMode == .endless ? 0 : 14) {
                                ForEach(0..<sheetCount, id: \.self) { index in
                                    let leaf = sheet(at: index)
                                    sheet(leaf, index: index, width: width)
                                        .background {
                                            GeometryReader { geometry in
                                                Color.clear.preference(key: PageFrames.self, value: [
                                                    index: geometry.frame(in: .named(paperViewport))
                                                ])
                                            }
                                            .allowsHitTesting(false)
                                        }
                                        .id(leaf.id)
                                }
                            }
                        }
                    }
                    .padding(scrollMode == .canvas ? 0 : 14)
                    .frame(minWidth: area.size.width)
                    .modifier(PageZoomEffect(preview: pageZoomPreview))
                    #if os(iOS)
                    .background {
                        FingerScroll(fingersOnly: pencilWriting && tool != .hand && tool != .text,
                                     canPinch: pencilWriting || tool == .hand || tool == .text,
                                     symmetric: scrollMode == .canvas, zoom: $zoom, preview: pageZoomPreview,
                                     jump: scrollMode == .canvas ? canvasJump : nil)
                    }
                    #else
                    .background {
                        TrackpadZoom(symmetric: scrollMode == .canvas, zoom: $zoom, preview: pageZoomPreview,
                                     jump: scrollMode == .canvas ? canvasJump : nil)
                    }
                    #endif
                }
                .modifier(NotebookScrollAnchor(canvas: scrollMode == .canvas))
                .coordinateSpace(name: paperViewport)
                .onPreferenceChange(PageFrames.self) { frames in
                    guard pageZoomPreview.transform.isIdentity else { return }
                    let focus = area.size.height * 0.55
                    func distance(_ frame: CGRect) -> CGFloat {
                        max(0, frame.minY - focus, focus - frame.maxY)
                    }
                    let nearest = frames.min { distance($0.value) < distance($1.value) }
                    if let index = nearest?.key, index < sheetCount, index != pageIndex { pageIndex = index }
                    if scrollMode == .endless, let last = frames[sheetCount - 1],
                       last.maxY <= area.size.height * 1.35 {
                        unfilledPaper.append(Leaf(stock: sheet(at: sheetCount - 1).stock))
                    }
                }
                .task(id: pageJump) {
                    guard let target = pageJump else { return }
                    if scrollMode == .canvas, let index = book.pages.firstIndex(where: { $0.id == target }) {
                        let tile = CanvasTile.positions(for: book.pages)[index]
                        let size = CGSize(width: width, height: width * CanvasTile.paperSize.height / CanvasTile.paperSize.width)
                        let offset = tile.offset(in: size)
                        canvasJump = CanvasJump(point: CGPoint(x: offset.width + size.width / 2,
                                                               y: offset.height + size.height / 2))
                    } else if scrollMode == .continuous || scrollMode == .endless {
                        reader.scrollTo(target, anchor: .topLeading)
                    }
                    pageJump = nil
                }
                .onChange(of: scrollMode) { _, mode in
                    finish(false)
                    clearSelection()
                    endText()
                    if mode != .paged { pageJump = page.id }
                }
                .scrollDisabled(!pencilWriting && tool != .hand && tool != .text)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        EditorToolPill(tool: $tool, pigment: pigment, nib: nib, penTip: inkPreferences.penTip,
                                       zoom: $zoom, stock: paperStock, scrolling: scrolling, isPDF: page.pdfPage != nil,
                                       supportsEndlessPaper: supportsEndlessPaper, pencilSetting: pencilSetting,
                                       pencilPalette: $pencilPalette, automaticMath: $automaticMath)
                        if tool == .text { textInstructions }
                        if tool == .lasso { selectionControls }
                    }
                }
                .background(FolioStyle.cream.overlay { FolioGrid() })
            }
        }
    }

    private func freeCanvas(width: CGFloat, viewport: CGSize) -> some View {
        let viewportSpace = paperViewport
        let size = CGSize(width: width, height: width * CanvasTile.paperSize.height / CanvasTile.paperSize.width)
        let indices = canvasIndices
        let side = CGFloat(2 * CanvasTile.radius + 1)
        return ZStack(alignment: .topLeading) {
            ForEach(canvasWindow.tiles, id: \.self) { cell in
                if let index = indices[cell] {
                    let leaf = sheet(at: index)
                    let offset = cell.offset(in: size)
                    sheet(leaf, index: index, width: width, tile: cell)
                        .offset(x: offset.width, y: offset.height)
                        .id(leaf.id)
                }
            }
            if let canvasCapture {
                freeCanvasInput(canvasCapture, scale: width / CanvasTile.paperSize.width, tileSize: size, indices: indices)
            }
            ForEach(canvasWindow.tiles, id: \.self) { cell in
                if let index = indices[cell] {
                    let leaf = sheet(at: index)
                    let offset = cell.offset(in: size)
                    pageControls(on: leaf, width: width, scale: width / leaf.size.width, graphs: graphLinks(on: leaf))
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                        .offset(x: offset.width, y: offset.height)
                }
            }
        }
        .frame(width: size.width * side, height: size.height * side, alignment: .topLeading)
        .background(FolioStyle.sheet)
        .onGeometryChange(for: CanvasViewport.self) { geometry in
            let frame = geometry.frame(in: .named(viewportSpace))
            let scale = max(0.01, frame.width / (size.width * side))
            return CanvasViewport(visible: CGRect(x: -frame.minX / scale, y: -frame.minY / scale,
                                                  width: viewport.width / scale, height: viewport.height / scale), tileSize: size)
        } action: { geometry in
            let window = geometry.window
            let indices = canvasIndices
            canvasWindow = window
            if pageZoomPreview.transform.isIdentity, canvasCapture?.bounds != geometry.captureBounds {
                canvasCapture = CanvasCapture(bounds: geometry.captureBounds)
            }
            canvasDrafts.append(contentsOf: window.tiles.filter { indices[$0] == nil }.map { Leaf(stock: .dots, canvasTile: $0) })
            if let id = pageJump, let index = sheetIndex(id: id) {
                pageIndex = index
            } else if let index = indices[window.focus] {
                pageIndex = index
            } else if let offset = canvasDrafts.firstIndex(where: { $0.canvasTile == window.focus }) {
                pageIndex = book.pages.count + offset
            }
        }
    }

    private var canvasIndices: [CanvasTile: Int] {
        var indices = Dictionary(uniqueKeysWithValues: CanvasTile.positions(for: book.pages).enumerated().map { ($1, $0) })
        for (offset, leaf) in canvasDrafts.enumerated() {
            if let tile = leaf.canvasTile, indices[tile] == nil { indices[tile] = book.pages.count + offset }
        }
        return indices
    }

    private func freeCanvasInput(_ capture: CanvasCapture, scale: CGFloat, tileSize: CGSize, indices: [CanvasTile: Int]) -> some View {
        let bounds = capture.bounds
        let origin = CanvasTile.origin.offset(in: tileSize)
        let offset = CGSize(width: origin.width + bounds.minX * scale, height: origin.height + bounds.minY * scale)
        let translation = CGSize(width: bounds.minX, height: bounds.minY)
        return Group {
            #if os(iOS)
            let hasGraphs = canvasWindow.tiles.contains { tile in
                guard let index = indices[tile] else { return false }
                return !graphLinks(on: sheet(at: index)).isEmpty
            }
            NativeInkCanvas(pageID: book.id, pageSize: bounds.size, scale: scale, pencilOnly: pencilWriting,
                            tool: tool, pigment: pigment.wrappedValue, nib: nib.wrappedValue,
                            penTip: inkPreferences.penTip.wrappedValue,
                            onCommit: { _, mark in addCanvasMark(mark.translated(by: translation)) },
                            hasGraphs: hasGraphs, plotAtPoint: { point in
                                let world = CGPoint(x: point.x + bounds.minX, y: point.y + bounds.minY)
                                let tile = CanvasTile.containingPaperPoint(world)
                                guard let index = indices[tile] else { return nil }
                                let corner = tile.paperOrigin
                                let local = CGPoint(x: world.x - corner.x, y: world.y - corner.y)
                                let leaf = sheet(at: index)
                                return graphLinks(on: leaf).last(where: { $0.graph?.bounds.contains(local) == true })
                                    .flatMap { NotebookPlot($0, on: leaf) }
                            }, onPlotTouch: handlePlotTouch)
                .allowsHitTesting(tool.isInkTool || (tool == .hand && hasGraphs))
                .accessibilityHidden(true)
            #else
            if tool.isInkTool {
                InkInput(pencilOnly: false, move: { samples in
                    if canvasDraftInk == nil {
                        canvasDraftInk = Mark(points: [], pigment: pigment.wrappedValue,
                                              width: nib.wrappedValue, highlighted: tool == .highlight)
                    }
                    canvasDraftInk?.append(samples, scale: 1 / scale)
                }, finish: { accepted in
                    if accepted, let mark = canvasDraftInk { addCanvasMark(mark.translated(by: translation)) }
                    canvasDraftInk = nil
                })
                .overlay {
                    if let mark = canvasDraftInk {
                        Canvas { context, _ in
                            context.withCGContext { cg in
                                cg.scaleBy(x: scale, y: scale)
                                Paper.draw(mark, in: cg, onDarkPaper: page.stock == .midnight)
                            }
                        }.allowsHitTesting(false)
                    }
                }
                .onDisappear { canvasDraftInk = nil }
                .accessibilityHidden(true)
            }
            #endif
            if tool == .erase {
                InkInput(pencilOnly: pencilWriting, move: { samples in
                    eraseOnFreeCanvas(samples, scale: scale, origin: bounds.origin)
                }, finish: { accepted in
                    let removed = erasures
                    erasures = []
                    guard accepted, !removed.isEmpty else { return }
                    cancelMath()
                    commitCanvas(canvasEdits(placing: [], replacing: removed))
                })
                .onDisappear { erasures = [] }
                .accessibilityHidden(true)
            }
        }
        .frame(width: bounds.width * scale, height: bounds.height * scale)
        .id(capture.id)
        .offset(x: offset.width, y: offset.height)
    }

    private func graphLinks(on leaf: Leaf) -> [LiveMathLink] {
        (leaf.mathLinks ?? []).filter { $0.state == .current && $0.graph?.ids.isEmpty == false }
    }

    private func sheet(_ leaf: Leaf, index: Int, width: CGFloat, tile: CanvasTile? = nil) -> some View {
        let scale = width / leaf.size.width
        let endless = scrollMode == .endless || tile != nil
        let precedingPaperHeight = tile.map { CGFloat($0.row) * leaf.size.height }
            ?? (endless && index > 0 ? CGFloat(index) * leaf.size.height : nil)
        let precedingPaperWidth = tile.map { CGFloat($0.column) * leaf.size.width }
        let graphs = graphLinks(on: leaf)
        return ZStack {
            let visible = visiblePage(leaf, dots: tile != nil)
            let background = leaf.pdfPage.flatMap { source?.page(at: $0) }
            #if os(iOS)
            WritingPage(page: visible, source: background, precedingPaperHeight: precedingPaperHeight, precedingPaperWidth: precedingPaperWidth)
            if let movingPlot, movingPlot.pageID == leaf.id,
               graphs.contains(where: { $0.id == movingPlot.linkID && $0.revision == movingPlot.revision }) {
                MovingGraphInk(preview: plotPreview, scale: scale, dark: leaf.stock == .midnight && leaf.pdfPage == nil)
                    .allowsHitTesting(false)
            }
            if tile == nil {
                NativeInkCanvas(pageID: leaf.id, pageSize: leaf.size, scale: scale,
                                pencilOnly: pencilWriting, tool: tool, pigment: pigment(on: leaf).wrappedValue,
                                nib: nib.wrappedValue, penTip: inkPreferences.penTip.wrappedValue,
                                onCommit: addNativeMark, hasGraphs: !graphs.isEmpty, plotAtPoint: { point in
                                    graphs.last(where: { $0.graph?.bounds.contains(point) == true }).flatMap { NotebookPlot($0, on: leaf) }
                                }, onPlotTouch: handlePlotTouch)
                    .id(leaf.id)
                    .modifier(DrawingSurface(page: leaf, number: scrollMode == .paged ? nil : index + 1))
                    .allowsHitTesting(tool.isInkTool || (tool == .hand && !graphs.isEmpty))
                    .accessibilityHidden(!tool.isInkTool)
            }
            #else
            PagePreview(page: visible, draft: gesturePage == leaf.id ? draft : nil, source: background, precedingPaperHeight: precedingPaperHeight, precedingPaperWidth: precedingPaperWidth)
            #endif
            if tool == .text {
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(Rectangle())
                        .gesture(SpatialTapGesture().onEnded { tap in
                            beginText(at: CGPoint(x: tap.location.x / scale, y: tap.location.y / scale), on: leaf)
                        })
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Place text on page").accessibilityIdentifier("textCanvas")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction {
                            beginText(at: CGPoint(x: leaf.textMargin, y: leaf.textMargin), on: leaf)
                        }
                    if textPage == leaf.id, let selected = activeText {
                        inlineEditor(selected, on: leaf, scale: scale)
                    }
                }
            } else if tool == .lasso {
                InkLasso(marks: leaf.ink ?? [], pageSize: leaf.size, scale: scale, pencilOnly: pencilWriting,
                         freeCanvas: tile != nil, selected: selection(on: leaf), move: moveSelection)
                    .id(leaf.id)
            } else if tool == .erase && tile == nil {
                pointInput(on: leaf, index: index, scale: scale)
            }
            #if os(macOS)
            if tile == nil && tool.isInkTool { pointInput(on: leaf, index: index, scale: scale) }
            #endif
            if tile != nil {
                Color.clear
                    .modifier(DrawingSurface(page: leaf, number: index + 1))
                    .allowsHitTesting(false)
                    .accessibilityHidden(!tool.isInkTool)
            }
        }
        .frame(width: width, height: leaf.size.height * scale)
        .clipped()
        .overlay(alignment: .topLeading) {
            if tile == nil { pageControls(on: leaf, width: width, scale: scale, graphs: graphs) }
        }
        .background {
            if !endless {
                Rectangle().fill(.white).shadow(color: FolioStyle.ink.opacity(0.13), radius: 3, y: 2)
            }
        }
        .overlay {
            if !endless {
                Rectangle().strokeBorder(FolioStyle.line, lineWidth: 0.7).allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func pageControls(on leaf: Leaf, width: CGFloat, scale: CGFloat, graphs: [LiveMathLink]) -> some View {
        if tool == .hand || tool.isInkTool {
            ForEach(graphs) { link in
                if let bounds = link.graph?.bounds {
                    #if os(iOS)
                    Color.clear
                        .frame(width: bounds.width * scale, height: bounds.height * scale)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Graph of " + link.expression)
                        .accessibilityIdentifier("inlinePlot")
                        .accessibilityValue("Axis range ±" + MathCalculation.format(link.plotLimit))
                        .accessibilityHint("Drag to move. Pinch to zoom.")
                        .accessibilityAdjustableAction { direction in
                            let limit = PlotScale.step(from: link.plotLimit, closer: direction == .increment)
                            if let limit, let plot = NotebookPlot(link, on: leaf) {
                                handlePlotTouch(.commit(plot.transform(translation: .zero, magnification: link.plotLimit / limit)))
                            }
                        }
                        .offset(x: bounds.minX * scale, y: bounds.minY * scale)
                    #else
                    if tool == .hand {
                        Button { inspect(link, on: leaf) } label: { Color.clear.contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .frame(width: bounds.width * scale, height: bounds.height * scale)
                            .offset(x: bounds.minX * scale, y: bounds.minY * scale)
                            .accessibilityLabel("Explore graph of " + link.expression)
                    }
                    #endif
                    Button { inspect(link, on: leaf) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(FolioStyle.ink)
                            .padding(6).background(FolioStyle.mint, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open full graph of " + link.expression)
                    .accessibilityIdentifier("openPlotZoom")
                    .offset(x: max(0, min(width - 44, bounds.maxX * scale - 44)),
                            y: max(0, bounds.minY * scale))
                }
            }
        }
        ForEach((leaf.mathLinks ?? []).filter { $0.state == .review && !$0.source.isEmpty }) { link in
            Button {
                if let row = link.row(in: leaf) {
                    mathReview = MathPrompt(pageID: leaf.id, row: row, input: link.expression, needsReview: true, linkedRevision: link.revision, alternatives: link.recognitionAlternatives ?? [])
                }
            } label: {
                Label("Review math", systemImage: "pencil")
                    .font(.caption).padding(8).background(FolioStyle.mint, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Review edited equation")
            .offset(x: max(0, min(width - 105, link.bounds.minX * scale)),
                    y: max(0, min(leaf.size.height * scale - 34, link.bounds.maxY * scale + 5)))
        }
        if let prompt = mathSuggestion, prompt.pageID == leaf.id {
            mathChip(prompt, math: PageMath(prompt.input), size: CGSize(width: width, height: leaf.size.height * scale), scale: scale)
        }
    }

    private func visiblePage(_ leaf: Leaf, dots: Bool) -> Leaf {
        var visible = leaf
        if dots, leaf.stock != .midnight { visible.stock = .dots }
        #if os(iOS)
        if let movingPlot, movingPlot.pageID == leaf.id,
           let ids = leaf.mathLinks?.first(where: { $0.id == movingPlot.linkID && $0.revision == movingPlot.revision })?.graph?.ids {
            visible.ink?.removeAll { ids.contains($0.id) }
        }
        #endif
        if !erasures.isEmpty { visible.ink?.removeAll { erasures.contains($0.id) } }
        if textPage == leaf.id, var active = activeText {
            active.text = ""
            visible.setText(active)
        }
        return visible
    }

    private func inlineEditor(_ selected: PageText, on leaf: Leaf, scale: CGFloat) -> some View {
        let block = leaf.allText.first { $0.id == selected.id } ?? selected
        let area = leaf.textArea(for: block)
        let used = leaf.occupiedArea(for: block)
        return InlineTextInput(value: block.text, scale: scale, ink: leaf.textInk, accept: { value in
            let fits = Paper.fits(value, in: area)
            textIsFull = !fits
            return fits
        }, changed: { value in
            guard textPage == leaf.id, activeText?.id == block.id,
                  let index = sheetIndex(id: leaf.id) else { return }
            var changed = block
            changed.text = value
            var next = sheet(at: index)
            next.setText(changed)
            if typedInSession { book.pages[index] = next }
            else { commit(next, at: index); typedInSession = true }
        })
        .id(block.id)
        .frame(width: min(area.width, max(56, used.width + 20)) * scale,
               height: min(area.height, used.height + 6) * scale)
        .overlay { Rectangle().strokeBorder(FolioStyle.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).allowsHitTesting(false) }
        .offset(x: area.minX * scale, y: area.minY * scale)
    }

    private func beginText(at point: CGPoint, on leaf: Leaf) {
        let block = leaf.textTarget(at: point)
        if textPage != leaf.id || activeText?.id != block.id {
            textPage = leaf.id
            activeText = PageText(id: block.id, origin: block.origin)
            typedInSession = false
        }
        textIsFull = false
    }

    private func endText() {
        textPage = nil
        activeText = nil
        typedInSession = false
        textIsFull = false
    }

    private func pointInput(on leaf: Leaf, index: Int, scale: CGFloat) -> some View {
        InkInput(pencilOnly: pencilWriting, move: { sample($0, on: leaf, scale: 1 / scale) }, finish: { accepted in
            if gesturePage == leaf.id { finish(accepted) }
        })
        .id(tool)
        .modifier(DrawingSurface(page: leaf, number: scrollMode == .paged ? nil : index + 1))
    }

    private func sample(_ samples: [InkSample], on leaf: Leaf, scale: CGFloat) {
        guard gesturePage == nil || gesturePage == leaf.id else { return }
        gesturePage = leaf.id
        if tool == .erase {
            let points = samples.map { $0.pagePoint(scale: scale) }
            for mark in leaf.ink ?? [] where mark.hits(any: points) {
                erasures.insert(mark.id)
            }
        } else if tool.isInkTool {
            if draft == nil {
                draft = Mark(points: [], pigment: pigment(on: leaf).wrappedValue, width: nib.wrappedValue, highlighted: tool == .highlight)
            }
            draft?.append(samples, scale: scale)
        }
    }

    #if os(iOS)
    private func handlePlotTouch(_ update: PlotTouchUpdate) {
        switch update {
        case .preview(let change):
            let key = MathRefresh(pageID: change.pageID, linkID: change.linkID, revision: change.revision)
            if movingPlot != key { movingPlot = key }
            plotPreview.strokes = change.strokes
        case .commit(let change):
            movingPlot = nil
            plotPreview.strokes = []
            guard let index = sheetIndex(id: change.pageID) else { return }
            var leaf = sheet(at: index)
            if change.apply(to: &leaf) { commit(leaf, at: index) }
        case .cancel(let id):
            if movingPlot?.linkID == id { movingPlot = nil; plotPreview.strokes = [] }
        case .open(let plot):
            guard let index = sheetIndex(id: plot.pageID) else { return }
            let page = sheet(at: index)
            guard let link = page.mathLinks?.first(where: { $0.id == plot.linkID && $0.revision == plot.revision }) else { return }
            inspect(link, on: page)
        }
    }
    #endif

    private func inspect(_ link: LiveMathLink, on leaf: Leaf) {
        guard let function = PageMath(link.expression)?.graph else { return }
        inspectedPlot = InspectedPlot(id: link.id, pageID: leaf.id, revision: link.revision, function: function,
                                      limit: link.plotLimit, center: link.plotCenter ?? .zero, dark: leaf.stock == .midnight && leaf.pdfPage == nil)
    }

    #if os(macOS)
    private func inspectGraph(at point: CGPoint, on leaf: Leaf) -> Bool {
        guard tool == .pen || tool == .hand, let link = leaf.mathLinks?.last(where: {
            $0.state == .current && $0.graph?.ids.isEmpty == false && $0.graph?.bounds.contains(point) == true
        }) else { return false }
        inspect(link, on: leaf)
        return true
    }

    private func isGraphTap(_ mark: Mark, on leaf: Leaf) -> Bool {
        let bounds = MathInkRow.bounds(of: [mark])
        return bounds.width <= 3 && bounds.height <= 3 && inspectGraph(at: CGPoint(x: bounds.midX, y: bounds.midY), on: leaf)
    }

    #endif

    private func addNativeMark(to pageID: UUID, mark: Mark) {
        guard let index = sheetIndex(id: pageID) else { return }
        var leaf = sheet(at: index)
        if leaf.ink == nil { leaf.ink = [] }
        leaf.ink?.append(mark)
        commitInk(leaf, at: index)
        considerMath(on: sheet(at: index))
    }

    private func addCanvasMark(_ mark: Mark) {
        let parts = mark.canvasParts()
        guard !parts.isEmpty else { return }
        let edits = canvasEdits(placing: parts)
        #if os(macOS)
        if let (leaf, _) = edits.first, parts.count == 1, let (_, part) = parts.first, isGraphTap(part, on: leaf) { return }
        #endif
        commitCanvas(edits)
        if let (_, leaf) = edits.first, edits.count == 1 { considerMath(on: leaf) } else { cancelMath() }
    }

    private func eraseOnFreeCanvas(_ samples: [InkSample], scale: CGFloat, origin: CGPoint) {
        let points = samples.map {
            CGPoint(x: $0.location.x / scale + origin.x, y: $0.location.y / scale + origin.y)
        }
        let indices = canvasIndices
        for (tile, hits) in Dictionary(grouping: points, by: CanvasTile.containingPaperPoint) {
            guard let index = indices[tile], index < book.pages.count else { continue }
            let corner = tile.paperOrigin
            let local = hits.map { CGPoint(x: $0.x - corner.x, y: $0.y - corner.y) }
            for mark in book.pages[index].ink ?? [] where mark.hits(any: local) {
                erasures.insert(mark.id)
            }
        }
    }

    private func canvasEdits(placing parts: [(CanvasTile, Mark)], replacing ids: Set<UUID> = []) -> [(Leaf, Leaf)] {
        let indices = canvasIndices
        let additions = Dictionary(grouping: parts, by: \.0)
        var touched = Set(additions.keys)
        if !ids.isEmpty {
            for (tile, index) in indices where index < book.pages.count {
                if book.pages[index].ink?.contains(where: { ids.contains($0.id) }) == true { touched.insert(tile) }
            }
        }
        return touched.sorted { ($0.row, $0.column) < ($1.row, $1.column) }.map { tile in
            let original: Leaf
            if let index = indices[tile] {
                original = index < book.pages.count ? book.pages[index] : canvasDrafts[index - book.pages.count]
            } else {
                original = Leaf(stock: .dots, canvasTile: tile)
            }
            var edited = original
            let remaining = (edited.ink ?? []).filter { !ids.contains($0.id) }
            edited.ink = remaining + (additions[tile] ?? []).map(\.1)
            edited.trackMathEdit(from: original)
            return (original, edited)
        }
    }

    private func cancelMath() {
        mathWork?.cancel()
        mathWork = nil
        mathSuggestion = nil
        solvingSelection = false
    }

    private func considerMath(on leaf: Leaf) {
        cancelMath()
        guard automaticMath, tool == .pen, let marks = leaf.ink,
              let row = MathInkRow.recentEquation(marks),
              !(leaf.mathLinks ?? []).contains(where: { !$0.source.isDisjoint(with: row.source.map(\.id)) }) else { return }
        readMath(row, pageID: leaf.id, reviewing: false)
    }

    private func solveSelection() {
        guard let pageID = selectionPage, let index = sheetIndex(id: pageID),
              let row = MathInkRow.selection((sheet(at: index).ink ?? []).filter { selectedInk.contains($0.id) })
        else {
            library.problem = "Select the Pencil strokes for one horizontal calculation."
            return
        }
        cancelMath()
        solvingSelection = true
        readMath(row, pageID: pageID, reviewing: true)
    }

    private func readMath(_ row: MathInkRow, pageID: UUID, reviewing: Bool) {
        mathWork = Task {
            if !reviewing && !row.rightSide.isEmpty {
                try? await Task.sleep(for: .milliseconds(520))
                guard !Task.isCancelled else { return }
            }
            let reading = await MathHandwriting.read(row)
            guard !Task.isCancelled else { return }
            solvingSelection = false
            guard let index = sheetIndex(id: pageID),
                  row.isPresent(in: sheet(at: index).ink ?? []) else { return }
            let prompt = MathPrompt(pageID: pageID, row: row, input: reading.input, needsReview: reading.needsReview, alternatives: reading.alternatives)
            if reviewing { mathReview = prompt }
            else if PageMath(reading.input) != nil || !row.rightSide.isEmpty { mathSuggestion = prompt }
        }
    }

    private func mathChip(_ prompt: MathPrompt, math: PageMath?, size: CGSize, scale: CGFloat) -> some View {
        let edge = prompt.row.bounds.maxX * scale
        let fitsRight = edge + 232 < size.width
        return HStack(spacing: 9) {
            if prompt.needsReview || math == nil {
                Button { mathReview = prompt } label: {
                    Label("Review math", systemImage: "equal.circle")
                }
                .accessibilityHint("Read as \(prompt.input)")
                .accessibilityIdentifier("insertHandwrittenMath")
            } else if let math {
                if let answer = math.answer, !prompt.answerInserted {
                    Button {
                        if !insertMath(.answer(input: prompt.input), for: prompt) { mathReview = prompt }
                    } label: {
                        Label(math.isEquation ? answer : prompt.preview(answer: answer), systemImage: "equal.circle")
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: 123)
                    }
                    .accessibilityLabel("Insert result \(answer)")
                    .accessibilityHint("Read as \(prompt.input)")
                    .accessibilityIdentifier("insertHandwrittenMath")
                }
                if math.graph != nil, !prompt.graphInserted {
                    Button {
                        if !insertMath(.plot(input: prompt.input, limit: 10), for: prompt) { mathReview = prompt }
                    } label: {
                        Label("Plot", systemImage: "chart.xyaxis.line")
                    }
                    .accessibilityLabel("Plot equation on page")
                    .accessibilityHint("Read as \(prompt.input)")
                    .accessibilityIdentifier("plotHandwrittenMath")
                }
                Button {
                    mathReview = prompt
                } label: {
                    Image(systemName: "pencil")
                        .padding(.horizontal, 5)
                }
                .accessibilityLabel("Review recognized expression")
                .accessibilityIdentifier("reviewHandwrittenMath")
            }
        }
        .buttonStyle(.plain)
        .font(.system(.caption, design: .rounded, weight: .semibold))
        .padding(.horizontal, 9)
        .frame(minHeight: 40)
        .foregroundStyle(FolioStyle.ink)
        .background(FolioStyle.mint, in: Capsule())
        .overlay { Capsule().strokeBorder(FolioStyle.ink.opacity(0.35)) }
        .fixedSize()
        .offset(x: fitsRight ? edge + 8 : max(4, min(prompt.row.bounds.minX * scale, size.width - 232)),
                y: max(4, min(size.height - 44, (fitsRight ? prompt.row.bounds.midY * scale - 20 : prompt.row.bounds.maxY * scale + 5))))
    }

    private func insertMath(_ action: MathInsertion, for prompt: MathPrompt) -> Bool {
        guard let index = sheetIndex(id: prompt.pageID) else { return false }
        var leaf = sheet(at: index)
        guard prompt.row.isPresent(in: leaf.ink ?? []) else { return false }
        let input: String
        switch action {
        case .answer(let value), .plot(let value, _), .update(let value, _): input = value
        }
        guard let math = PageMath(input) else { return false }
        var link = leaf.link(for: prompt.row) ?? LiveMathLink(row: prompt.row, expression: input)
        if let revision = prompt.linkedRevision, revision != link.revision { return false }
        let reading = MathReading(native: input, optical: nil)
        switch action {
        case .answer:
            guard let answer = math.answer else { return false }
            let text = math.isEquation || prompt.endsInEquals ? answer : "= " + answer
            let old = link.answer
            leaf.ink?.removeAll { old?.ids.contains($0.id) == true }
            guard let marks = leaf.mathAnswer(text, for: prompt.row, beside: !math.isEquation, previousBounds: old?.bounds) else { return false }
            leaf.ink = (leaf.ink ?? []) + marks
            link.answer = .init(marks)
        case .plot(_, let limit):
            guard let graph = math.graph else { return false }
            let old = link.graph
            leaf.ink?.removeAll { old?.ids.contains($0.id) == true }
            let plot = old == nil ? MathPlot.fitting(graph, preferred: limit)
                : MathPlot(function: graph, limit: limit, center: link.plotCenter ?? .zero)
            guard let marks = leaf.mathGraph(plot, for: prompt.row, previousBounds: old?.bounds) else { return false }
            leaf.ink = (leaf.ink ?? []) + marks
            link.plotLimit = plot.limit
            link.graph = .init(marks)
        case .update(_, let limit): link.plotLimit = limit
        }
        let refresh = link.expression != input || link.state != .current
        link.revision = UUID()
        link.expression = input
        link.state = .current
        leaf.saveLink(link)
        if refresh {
            leaf.refreshMath(id: link.id, revision: link.revision, reading: reading)
        }
        commit(leaf, at: index)
        clearSelection()
        if var remaining = mathSuggestion, remaining.id == prompt.id,
           !remaining.needsReview, let math = PageMath(prompt.input) {
            switch action {
            case .answer: remaining.answerInserted = true
            case .plot: remaining.graphInserted = true
            case .update: break
            }
            if (math.answer != nil && !remaining.answerInserted) || (math.graph != nil && !remaining.graphInserted) {
                mathSuggestion = remaining
                return true
            }
        }
        cancelMath()
        return true
    }

    private func selection(on leaf: Leaf) -> Binding<Set<UUID>> {
        Binding(get: { selectionPage == leaf.id ? selectedInk : [] }, set: { chosen in
            cancelMath()
            selectionPage = leaf.id
            selectedInk = chosen
        })
    }

    private func clearSelection() {
        selectionPage = nil
        selectedInk.removeAll()
    }

    private var selectionControls: some View {
        HStack {
            if selectedInk.isEmpty {
                Text("Circle or tap handwriting to select it.")
            } else {
                Text("\(selectedInk.count) selected")
                Spacer()
                if solvingSelection {
                    ProgressView().controlSize(.small).accessibilityLabel("Reading handwriting")
                } else {
                    Button("Solve") {
                        solveSelection()
                    }.accessibilityLabel("Solve selected handwriting").accessibilityIdentifier("solveMath")
                }
                Button("Deselect") { clearSelection(); cancelMath() }
                Button("Delete", role: .destructive) {
                    guard let index = sheetIndex(id: selectionPage) else { return }
                    var next = sheet(at: index)
                    next.ink?.removeAll { selectedInk.contains($0.id) }
                    clearSelection()
                    cancelMath()
                    commitInk(next, at: index)
                }
                .accessibilityLabel("Delete selected ink")
            }
        }
        .font(.system(.caption, design: .rounded).weight(.medium))
        .padding(.horizontal, 12).frame(minHeight: 32)
        .background(FolioStyle.sky.opacity(0.7), in: Capsule())
    }

    private func moveSelection(_ offset: CGSize) {
        guard offset != .zero, !selectedInk.isEmpty,
              let index = sheetIndex(id: selectionPage) else { return }
        cancelMath()
        var next = sheet(at: index)
        if scrollMode == .canvas, let tile = canvasIndices.first(where: { $0.value == index })?.key {
            let corner = tile.paperOrigin
            let translation = CGSize(width: corner.x + offset.width, height: corner.y + offset.height)
            let marks = (next.ink ?? []).filter { selectedInk.contains($0.id) }
            let parts = marks.flatMap { $0.translated(by: translation).canvasParts() }
            guard !parts.isEmpty else { return }
            let edits = canvasEdits(placing: parts, replacing: selectedInk)
            commitCanvas(edits)
            if let owner = edits.map(\.1).first(where: { $0.ink?.contains(where: { selectedInk.contains($0.id) }) == true }),
               !parts.contains(where: { $0.0 == tile }) {
                selectionPage = owner.id
            }
            return
        }
        next.ink = next.ink?.map { selectedInk.contains($0.id) ? $0.translated(by: offset) : $0 }
        commitInk(next, at: index)
    }

    private func finish(_ accepted: Bool) {
        defer {
            gesturePage = nil
            draft = nil
            erasures = []
        }
        guard accepted, let index = sheetIndex(id: gesturePage) else { return }
        var next = sheet(at: index)
        if !erasures.isEmpty {
            next.ink?.removeAll { erasures.contains($0.id) }
        } else if let draft, !draft.points.isEmpty {
            #if os(macOS)
            if isGraphTap(draft, on: next) { return }
            #endif
            if next.ink == nil { next.ink = [] }
            next.ink?.append(draft)
        } else {
            return
        }
        commitInk(next, at: index)
        if draft != nil { considerMath(on: sheet(at: index)) } else { cancelMath() }
    }

    private func commitInk(_ edited: Leaf, at index: Int) {
        let original = sheet(at: index)
        var next = edited
        next.trackMathEdit(from: original)
        let removed = Set((original.ink ?? []).map(\.id)).subtracting((next.ink ?? []).map(\.id))
        let neighbors = removed.isEmpty ? [] : book.pages.compactMap { leaf -> (Leaf, Leaf)? in
            guard leaf.id != next.id, let marks = leaf.ink, marks.contains(where: { removed.contains($0.id) }) else { return nil }
            var changed = leaf
            changed.ink?.removeAll { removed.contains($0.id) }
            changed.trackMathEdit(from: leaf)
            return (leaf, changed)
        }
        if neighbors.isEmpty { commit(next, at: index) }
        else { commitCanvas([(original, next)] + neighbors) }
    }

    private func commitCanvas(_ edits: [(before: Leaf, after: Leaf)]) {
        let focus = page.id
        var updated = book
        for (_, leaf) in edits {
            if let index = updated.pages.firstIndex(where: { $0.id == leaf.id }) { updated.pages[index] = leaf }
            else { updated.pages.append(leaf) }
        }
        rememberEdit(edits.map(\.before))
        let touched = Set(edits.map { $0.after.id })
        canvasDrafts.removeAll { touched.contains($0.id) }
        book = updated
        pageIndex = sheetIndex(id: focus) ?? 0
    }

    private func rememberEdit(_ previous: [Leaf]) {
        if undoStack.count >= 60 { undoStack.removeFirst() }
        undoStack.append(previous)
        redoStack = []
    }

    private func commit(_ next: Leaf, at index: Int? = nil) {
        let index = index ?? pageIndex
        rememberEdit([sheet(at: index)])
        if index < book.pages.count {
            book.pages[index] = next
        } else if scrollMode == .canvas {
            let focus = page.id
            book.pages.append(next)
            canvasDrafts.remove(at: index - (book.pages.count - 1))
            pageIndex = sheetIndex(id: focus) ?? 0
        } else {
            // Keep extra paper transient until it is edited. Retain any intervening
            // space, with stable sheet IDs, when that ink or text becomes part of the book.
            let count = index - book.pages.count + 1
            var updated = book
            updated.pages.append(contentsOf: unfilledPaper.prefix(count - 1))
            updated.pages.append(next)
            book = updated
            unfilledPaper.removeFirst(count)
        }
    }

    private func undo() {
        cancelMath()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(restore(previous))
    }

    private func redo() {
        cancelMath()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(restore(next))
    }

    private func restore(_ leaves: [Leaf]) -> [Leaf] {
        var updated = book
        var replaced: [Leaf] = []
        for leaf in leaves {
            guard let index = updated.pages.firstIndex(where: { $0.id == leaf.id }) else { continue }
            replaced.append(updated.pages[index])
            updated.pages[index] = leaf
        }
        book = updated
        if leaves.count == 1, let index = sheetIndex(id: leaves.first?.id) { revealEdit(at: index) }
        else { endText(); clearSelection() }
        return replaced
    }

    private func revealEdit(at index: Int) {
        if index != pageIndex { select(index) }
        else {
            endText()
            clearSelection()
        }
    }

    private func select(_ index: Int) {
        guard (0..<sheetCount).contains(index) else { return }
        cancelMath()
        finish(false)
        endText()
        clearSelection()
        pageIndex = index
        pageJump = sheet(at: index).id
    }
    private func appendPage() {
        book.pages.append(Leaf(stock: page.stock))
        select(book.pages.count - 1)
    }
}

private struct PageFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct DrawingSurface: ViewModifier {
    let page: Leaf
    let number: Int?

    func body(content: Content) -> some View {
        let paper = page.pdfPage == nil ? "\(page.stock.label) paper" : "PDF page"
        let results = (page.mathLinks ?? []).filter { $0.state == .current }.flatMap { link -> [String] in
            guard let math = PageMath(link.expression) else { return [] }
            return [link.answer?.ids.isEmpty == false ? math.answer.map { "Answer " + $0 } : nil,
                    link.graph?.ids.isEmpty == false ? math.graph.map { "Graph " + $0.title } : nil].compactMap { $0 }
        }
        content
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Drawing surface, \(page.ink?.count ?? 0) \(page.ink?.count == 1 ? "stroke" : "strokes")")
            .accessibilityIdentifier(number.map { "pageCanvas-\($0)" } ?? "pageCanvas")
            .accessibilityValue(([paper] + results).joined(separator: ". "))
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
