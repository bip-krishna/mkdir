import SwiftUI

private enum ShelfSection: String, CaseIterable {
    case library, linked, paper, cloud

    var label: String {
        switch self {
        case .library: "Bookshelf"
        case .linked: "Linked PDFs"
        case .paper: "Paper tray"
        case .cloud: "Cloud Files"
        }
    }

    var symbol: String {
        switch self {
        case .library: "books.vertical"
        case .linked: "link"
        case .paper: "square.stack.3d.up"
        case .cloud: "cloud"
        }
    }

    var color: Color {
        switch self {
        case .library: FolioStyle.blush
        case .linked: FolioStyle.sky
        case .paper: FolioStyle.butter
        case .cloud: FolioStyle.mint
        }
    }
}

struct Shelf: View {
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var route: [UUID] = []
    @State private var startingPaper: Stock?
    @State private var linkSelection = false
    @State private var pickingPDF = false
    @State private var readingPDF = false
    @State private var renaming: Book?
    @State private var deleting: Book?
    @State private var revisedTitle = ""
    @State private var query = ""
    @State private var section = ShelfSection.library
    @State private var searching = false
    @State private var alphabetical = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack(path: $route) {
            GeometryReader { geometry in
                let wide = geometry.size.width >= 780 && !textSize.isAccessibilitySize
                HStack(spacing: 0) {
                    if wide { indexRail }
                    ScrollView {
                        VStack(alignment: .leading, spacing: wide ? 26 : 18) {
                            if !wide {
                                let masthead = textSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                    : AnyLayout(HStackLayout())
                                masthead {
                                    FolioWordmark()
                                    if !textSize.isAccessibilitySize { Spacer(minLength: 4) }
                                    actions(wide: false)
                                }
                                if textSize.isAccessibilitySize {
                                    ScrollView(.horizontal, showsIndicators: false) { navigationTabs }
                                } else { navigationTabs }
                            }
                            HStack(alignment: .center, spacing: 8) {
                                shelfHeading(section == .library ? "My notebooks" : section.label,
                                             size: wide ? 38 : 29)
                                Spacer(minLength: 2)
                                if wide { actions(wide: true) }
                                if !wide && (section == .library || section == .linked) && !library.books.isEmpty { searchButton }
                            }
                            if section == .cloud {
                                DriveShelf { route.append($0) }
                            } else if section == .paper {
                                paperLibrary
                            } else {
                                if (searching || wide) && !library.books.isEmpty { searchField }
                                notebookGallery(wide: wide, width: geometry.size.width)
                                if section == .library && query.isEmpty {
                                    VStack(alignment: .leading, spacing: 12) {
                                        sectionLabel("Paper tray", icon: "square.stack.3d.up")
                                        paperTiles
                                    }
                                    if !library.books.isEmpty { recentNotebooks }
                                }
                            }
                        }
                        .frame(maxWidth: 1000, alignment: .leading)
                        .padding(.horizontal, wide ? 32 : 19)
                        .padding(.top, wide ? 28 : 9)
                        .padding(.bottom, 32)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .background(FolioStyle.cream)
            .foregroundStyle(FolioStyle.ink)
            .environment(\.colorScheme, .light)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: UUID.self) { id in
                if let current = library.books.first(where: { $0.id == id }) {
                    Editor(book: Binding(get: { library.books.first(where: { $0.id == id }) ?? current }, set: { library.update($0) }))
                        .onAppear { library.trackOpenNotebook(id, opening: true) }
                        .onDisappear {
                            library.trackOpenNotebook(id, opening: false)
                            library.flushAll()
                            if current.notebookDrive != nil { Task { await library.refreshDriveNotebooks() } }
                        }
                }
            }
        }
        .disabled(readingPDF)
        .onChange(of: library.books.isEmpty) { _, empty in
            if empty { query = ""; searching = false }
        }
        .overlay { if readingPDF { ProgressView("Importing PDF…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .pickPDF(isPresented: $pickingPDF) { result in
            Task {
                readingPDF = true
                defer { readingPDF = false }
                do {
                    let url = try result.get()
                    if linkSelection {
                        let id = try await library.openLinked(url)
                        route.append(id)
                    } else {
                        let imported = try await PDFExchange.readFile(url)
                        try library.importPDF(imported)
                        route.append(imported.book.id)
                    }
                } catch where (error as NSError).code == NSUserCancelledError { }
                catch { library.problem = error.localizedDescription }
            }
        }
        .sheet(item: $startingPaper) { paper in
            NewBook(stock: paper) { title, cover, stock in
                if let id = library.create(title: title, cover: cover, stock: stock) {
                    startingPaper = nil
                    route.append(id)
                }
            }
        }
        .alert("Rename notebook", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { book in
            TextField("Notebook title", text: $revisedTitle)
            Button("Save") { library.rename(book.id, to: revisedTitle) }.disabled(revisedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete notebook?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { book in
            Button("Delete", role: .destructive) { library.delete(book.id) }
            Button("Cancel", role: .cancel) {}
        } message: { book in Text("“\(book.title)” and its pages will be removed from this device.") }
        .alert("Library notice", isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })) {
            Button("OK") { library.problem = nil }
        } message: { Text(library.problem ?? "") }
    }

    private func newNotebook(_ paper: Stock = .ruled) {
        startingPaper = paper
    }

    private var indexRail: some View {
        VStack(alignment: .leading, spacing: 28) {
            FolioWordmark()
            VStack(spacing: 9) {
                ForEach(ShelfSection.allCases, id: \.self) { item in
                    tab(item, wide: true)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 15).padding(.vertical, 26)
        .frame(width: textSize >= .xxLarge ? 202 : 170)
        .background {
            ZStack(alignment: .bottom) {
                FolioStyle.sheet
                FolioGrid(spacing: 16)
                HStack(spacing: -6) {
                    FolioTape().fill(FolioStyle.sky).frame(width: 45, height: 15).rotationEffect(.degrees(-11))
                    FolioTape().fill(FolioStyle.blush).frame(width: 45, height: 15).rotationEffect(.degrees(9))
                }.padding(.bottom, 28)
            }.accessibilityHidden(true)
        }
        .overlay(alignment: .trailing) { Rectangle().fill(FolioStyle.line).frame(width: 1) }
    }

    private var navigationTabs: some View {
        HStack(spacing: 8) {
            ForEach(ShelfSection.allCases, id: \.self) { item in tab(item, wide: false) }
        }
    }

    private func tab(_ item: ShelfSection, wide: Bool) -> some View {
        let selected = section == item
        return Button {
            section = item
            query = ""
            searching = false
            searchFocused = false
        } label: {
            Group {
                if wide {
                    HStack(spacing: 7) {
                        Image(systemName: item.symbol)
                        Text(item.label)
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol).font(.body.weight(.medium))
                        Text(item == .cloud ? "Cloud" : item.label)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .font((wide ? Font.subheadline : .caption).weight(selected ? .bold : .medium))
            .padding(.horizontal, wide ? 12 : 6)
            .padding(.vertical, wide ? 0 : 6)
            .frame(minHeight: wide ? 39 : 52)
            .background(selected ? item.color : FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? FolioStyle.ink.opacity(0.45) : FolioStyle.line)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(item.label)
        .accessibilityIdentifier("shelf-" + item.rawValue)
    }

    private func shelfHeading(_ title: String, size: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(title).font(FolioStyle.display(size)).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "sparkle").font(.system(size: 11, weight: .bold))
                .foregroundStyle(FolioStyle.accent).accessibilityHidden(true).padding(.top, 3)
        }.accessibilityAddTraits(.isHeader)
    }

    private func actions(wide: Bool) -> some View {
        HStack(spacing: 6) {
            Menu {
                Button("Link PDF for auto-save…") { linkSelection = true; pickingPDF = true }
                Button("Import a copy…") { linkSelection = false; pickingPDF = true }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.badge.plus")
                    if wide { Text("Open PDF") }
                }
                .font(.subheadline.weight(.semibold)).padding(.horizontal, wide ? 12 : 0)
                .frame(minWidth: 44, minHeight: 38)
                .background(FolioStyle.sheet, in: Capsule())
                .overlay { Capsule().strokeBorder(FolioStyle.line) }
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
            .frame(minHeight: 44).accessibilityIdentifier("openPDF")
            .accessibilityLabel("Open PDF").help("Open PDF from Google Drive or Files")
            Button { newNotebook() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                    Text(wide ? "New notebook" : "New")
                }
                .font(.subheadline.bold()).padding(.horizontal, 12)
                .frame(minHeight: 38)
                .background(FolioStyle.blush, in: Capsule())
                .overlay { Capsule().strokeBorder(FolioStyle.ink.opacity(0.35)) }
                .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("newNotebook").accessibilityLabel("New notebook")
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }

    private var searchButton: some View {
        Button {
            searching.toggle()
            if !searching { query = "" }
        } label: {
            Image(systemName: searching ? "xmark" : "magnifyingglass")
                .font(.body.weight(.medium)).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(searching ? "Close search" : "Find a notebook")
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(FolioStyle.muted)
            TextField("Find a notebook", text: $query)
                .textFieldStyle(.plain).focused($searchFocused)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(minWidth: 36, minHeight: 43)
                }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 13)
        .frame(minHeight: 43)
        .background(FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FolioStyle.line) }
        .onAppear { if searching { searchFocused = true } }
    }

    private var matches: [Book] {
        let books = library.books.filter {
            (section != .linked || $0.link != nil) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        if alphabetical { return books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
        return books.sorted { $0.modified > $1.modified }
    }

    @ViewBuilder
    private func notebookGallery(wide: Bool, width: CGFloat) -> some View {
        let books = matches
        if books.isEmpty {
            if !query.isEmpty {
                Text("No matching notebooks").font(.callout).foregroundStyle(FolioStyle.muted)
            } else {
                emptyShelf
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(books.count) \(books.count == 1 ? "notebook" : "notebooks")")
                        .font(.caption.weight(.semibold)).foregroundStyle(FolioStyle.muted)
                    Spacer()
                    Menu {
                        Picker("Sort notebooks", selection: $alphabetical) {
                            Text("Last edited").tag(false)
                            Text("Title").tag(true)
                        }
                    } label: {
                        Label(alphabetical ? "By title" : "Last edited", systemImage: "arrow.up.arrow.down")
                            .font(.caption.weight(.semibold))
                    }.menuStyle(.button).buttonStyle(.plain).accessibilityLabel("Sort notebooks")
                }
                let columns: [GridItem] = if textSize.isAccessibilitySize {
                    [GridItem(.adaptive(minimum: 215, maximum: 415), spacing: 16)]
                } else if width < 540 {
                    Array(repeating: GridItem(.flexible(), spacing: 14), count: 2)
                } else {
                    [GridItem(.adaptive(minimum: 150, maximum: 230), spacing: wide ? 20 : 14)]
                }
                LazyVGrid(columns: columns,
                          alignment: .leading, spacing: 17) {
                    ForEach(books) { book in
                        NavigationLink(value: book.id) { BookCover(book: book) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("book-" + book.title)
                            .contextMenu {
                                Button("Rename notebook") { revisedTitle = book.title; renaming = book }
                                Button("Delete notebook", role: .destructive) { deleting = book }
                            }
                    }
                }
            }
        }
    }

    private var emptyShelf: some View {
        let linked = section == .linked
        return VStack(spacing: 12) {
            HStack(spacing: -10) {
                FolioSticker(cover: .clay).rotationEffect(.degrees(-12))
                FolioSticker(cover: linked ? .indigo : .fern).rotationEffect(.degrees(6))
            }
            .frame(width: 148, height: 72)
            .accessibilityHidden(true)
            Text(linked ? "Link your first PDF" : "Start your first notebook")
                .font(FolioStyle.display(24)).multilineTextAlignment(.center)
            Button {
                if linked { linkSelection = true; pickingPDF = true } else { newNotebook() }
            } label: {
                Label(linked ? "Choose a PDF" : "Create notebook", systemImage: linked ? "link" : "plus")
                    .font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 10)
                    .background(linked ? FolioStyle.sky : FolioStyle.butter, in: Capsule())
            }.buttonStyle(.plain)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background {
            ZStack { FolioStyle.sheet; FolioGrid(spacing: 17) }
                .clipShape(RoundedRectangle(cornerRadius: 15))
        }
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(FolioStyle.line) }
        .overlay(alignment: .topLeading) {
            FolioTape().fill(FolioStyle.blush).frame(width: 54, height: 15)
                .rotationEffect(.degrees(-9)).offset(x: 14, y: -4).accessibilityHidden(true)
        }
    }

    private func sectionLabel(_ title: String, icon: String) -> some View {
        Label {
            Text(title).font(FolioStyle.display(23))
        } icon: {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
        }.accessibilityAddTraits(.isHeader)
    }

    private var paperTiles: some View {
        PaperOptions { paper in newNotebook(paper) }
    }

    private var paperLibrary: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose a paper to start a notebook.")
                .font(.subheadline).foregroundStyle(FolioStyle.muted)
            paperTiles
        }
    }

    private var recentNotebooks: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Recently edited", icon: "clock")
            VStack(spacing: 0) {
                ForEach(library.books.sorted { $0.modified > $1.modified }.prefix(3)) { book in
                    NavigationLink(value: book.id) {
                        HStack(spacing: 12) {
                            Image(systemName: book.link == nil ? "book.closed" : "link")
                                .frame(width: 36, height: 36)
                                .background(book.cover.tint, in: RoundedRectangle(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(book.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                Text(book.modified, format: .dateTime.month(.abbreviated).day())
                                    .foregroundStyle(FolioStyle.muted).font(.caption)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(FolioStyle.muted)
                        }
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("recent-" + book.title)
                }
            }
            .background(FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(FolioStyle.line) }
        }
    }
}
