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
    @State private var typing = false
    @State private var typed = ""

    private var page: Leaf { book.pages[pageIndex] }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 740
            HStack(spacing: 0) {
                if wide { pageRail.frame(width: 144); Divider() }
                VStack(spacing: 0) {
                    if let link = book.link {
                        LinkedPDFBar(id: book.id, link: link)
                        Divider()
                    }
                    tools
                    Divider()
                    canvas
                    Divider()
                    HStack {
                        Button { select(pageIndex - 1) } label: { Image(systemName: "chevron.left") }.disabled(pageIndex == 0).accessibilityLabel("Previous page")
                        Text("Page \(pageIndex + 1) of \(book.pages.count)").font(.system(.caption, design: .monospaced))
                        Button { select(pageIndex + 1) } label: { Image(systemName: "chevron.right") }.disabled(pageIndex + 1 >= book.pages.count).accessibilityLabel("Next page")
                        Spacer()
                        Button { appendPage() } label: { Label("Add page", systemImage: "plus") }.keyboardShortcut("n", modifiers: [.command, .option])
                    }.buttonStyle(.borderless).padding(.horizontal, 16).frame(minHeight: 44)
                }
            }
        }.navigationTitle(book.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        // A rightward pen stroke must reach the canvas instead of the navigation stack.
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Label("Notebooks", systemImage: "chevron.backward") }
            }
        }
        #endif
        .onAppear {
            if book.pages.contains(where: { $0.pdfPage != nil }) {
                source = CGPDFDocument(library.sourceURL(for: book.id) as CFURL)
                if source == nil { library.problem = PDFIssue.missingSource.localizedDescription }
            }
        }
        .toolbar {
            Button {
                Task {
                    exporting = true
                    defer { exporting = false }
                    do {
                        exportFile = try await PDFExchange.export(book, sourceURL: library.sourceURL(for: book.id))
                        choosingDestination = true
                    } catch { library.problem = error.localizedDescription }
                }
            } label: { Label("Export PDF", systemImage: "square.and.arrow.up") }
            .disabled(exporting).help("Export PDF").keyboardShortcut("e", modifiers: [.command, .shift])
        }
        .fileExporter(isPresented: $choosingDestination, document: exportFile, contentType: .pdf, defaultFilename: book.title) { result in
            exportFile = nil
            if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError { library.problem = error.localizedDescription }
        }
        .sheet(isPresented: $typing) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Page text").font(.system(.title, design: .serif))
                TextEditor(text: $typed).font(.body).frame(minHeight: 160)
                if !Paper.fits(typed, size: page.size) {
                    Text("This text exceeds one page. Move the extra text to another page.").font(.caption)
                }
                HStack {
                    Button("Cancel") { typing = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Done") {
                        var next = page
                        next.text = typed
                        if typed != page.text { commit(next) }
                        typing = false
                    }.buttonStyle(.borderedProminent).disabled(!Paper.fits(typed, size: page.size))
                }
            }.padding(20).frame(idealWidth: 480, idealHeight: 400)
        }
    }

    private var pageRail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Pages").font(.system(.headline, design: .serif))
                ForEach(Array(book.pages.enumerated()), id: \.element.id) { index, leaf in
                    Button { select(index) } label: {
                        VStack(spacing: 4) {
                            PagePreview(page: leaf, source: leaf.pdfPage.flatMap { source?.page(at: $0) }).frame(width: 76, height: 98)
                            Text("\(index + 1)").font(.caption.monospacedDigit())
                        }.padding(6).frame(maxWidth: .infinity)
                            .background(pageIndex == index ? Color.vermilion.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain).accessibilityLabel("Page \(index + 1)")
                }
            }.padding(12)
        }
    }

    private var tools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(Tool.allCases, id: \.self) { item in
                    Button { tool = item } label: {
                        Image(systemName: item.symbol).frame(width: 39, height: 40)
                            .foregroundStyle(item == tool ? .white : .primary)
                            .background(item == tool ? Color.vermilion : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }.accessibilityLabel(item.rawValue.capitalized).help(item.rawValue.capitalized)
                }
                Button { typed = page.text; typing = true } label: { Image(systemName: "textformat").frame(width: 39, height: 40) }.accessibilityLabel("Edit page text").help("Edit page text")
                Menu {
                    Picker("Ink", selection: $pigment) { ForEach(Pigment.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                    Picker("Pen width", selection: $nib) { Text("Fine").tag(CGFloat(1.3)); Text("Medium").tag(CGFloat(2.5)); Text("Broad").tag(CGFloat(5)) }
                } label: { Circle().fill(Color(cgColor: pigment.color)).frame(width: 17, height: 17).padding(9) }
                .accessibilityLabel("Ink settings").help("Ink settings")
                Divider().frame(height: 20)
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward").padding(8) }.disabled(undoStack.isEmpty).keyboardShortcut("z").accessibilityLabel("Undo").help("Undo")
                Button { redo() } label: { Image(systemName: "arrow.uturn.forward").padding(8) }.disabled(redoStack.isEmpty).keyboardShortcut("z", modifiers: [.command, .shift]).accessibilityLabel("Redo").help("Redo")
                Menu {
                    Picker("Page zoom", selection: $zoom) { Text("Fit width").tag(CGFloat(1)); Text("150%").tag(CGFloat(1.5)); Text("200%").tag(CGFloat(2)) }
                    Picker("Paper", selection: Binding(get: { page.stock }, set: { var next = page; next.stock = $0; commit(next) })) {
                        ForEach(Stock.allCases) { Text($0.label).tag($0) }
                    }.disabled(page.pdfPage != nil)
                } label: { Image(systemName: "slider.horizontal.3").padding(8) }.accessibilityLabel("Page settings").help("Paper and zoom")
            }.buttonStyle(.plain).padding(.horizontal, 8).padding(.vertical, 3)
        }
    }

    private var canvas: some View {
        GeometryReader { area in
            let width = max(40, min(area.size.width - 28, 760)) * zoom
            let height = width * page.size.height / page.size.width
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    PagePreview(page: visiblePage, draft: draft, source: page.pdfPage.flatMap { source?.page(at: $0) })
                    if tool != .hand {
                        InkInput(move: { points in sample(points, scale: page.size.width / width) }, finish: finish)
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isImage)
                            .accessibilityLabel("Drawing surface, \(page.ink?.count ?? 0) \(page.ink?.count == 1 ? "stroke" : "strokes")")
                            .accessibilityIdentifier("pageCanvas")
                    }
                }.frame(width: width, height: height).shadow(color: .black.opacity(0.17), radius: 4, y: 2)
                    .padding(14).frame(minWidth: area.size.width)
            }.scrollDisabled(tool != .hand).background(Color.gray.opacity(0.16))
        }
    }

    private var visiblePage: Leaf {
        guard !erasures.isEmpty else { return page }
        var visible = page
        visible.ink?.removeAll { erasures.contains($0.id) }
        return visible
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
        redoStack.append(page)
        book.pages[pageIndex] = previous
    }
    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(page)
        book.pages[pageIndex] = next
    }
    private func select(_ index: Int) {
        guard book.pages.indices.contains(index), index != pageIndex else { return }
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
