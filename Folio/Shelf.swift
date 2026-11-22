import SwiftUI
import UniformTypeIdentifiers

struct Shelf: View {
    @Environment(Library.self) private var library
    @State private var route: [UUID] = []
    @State private var creating = false
    @State private var pickingPDF = false
    @State private var readingPDF = false
    @State private var renaming: Book?
    @State private var deleting: Book?
    @State private var revisedTitle = ""
    @State private var query = ""
    var body: some View {
        NavigationStack(path: $route) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Folio", systemImage: "books.vertical").font(.headline).foregroundStyle(Color.vermilion)
                            Text("Notebooks").font(.system(size: 44, weight: .medium, design: .serif))
                        }
                        Spacer()
                        Button { pickingPDF = true } label: {
                            Image(systemName: "rectangle.and.paperclip").font(.title3).frame(width: 40, height: 40)
                        }.buttonStyle(.plain).accessibilityLabel("Import PDF").help("Import PDF").keyboardShortcut("i", modifiers: [.command, .shift])
                        Button { creating = true } label: { Image(systemName: "plus").font(.title3.bold()).frame(width: 40, height: 40) }
                            .buttonStyle(.plain).foregroundStyle(Color.parchment).background(Color.graphite, in: Circle())
                            .accessibilityIdentifier("newNotebook").accessibilityLabel("New notebook").keyboardShortcut("n", modifiers: [.command, .shift])
                    }
                    Divider()
                    if library.books.isEmpty {
                        VStack(spacing: 20) {
                            Landscape().frame(maxWidth: 380).frame(height: 150).background(Cover.fern.tint).clipShape(RoundedRectangle(cornerRadius: 5))
                            Text("Start your first notebook").font(.system(.title2, design: .serif))
                            Button("New notebook") { creating = true }.buttonStyle(.borderedProminent)
                        }.padding(.vertical, 32).frame(maxWidth: .infinity)
                    } else {
                        TextField("Find a notebook", text: $query).textFieldStyle(.roundedBorder)
                        let matches = library.books.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                        if matches.isEmpty { Text("No matching notebooks").foregroundStyle(.secondary) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 245), spacing: 18)], alignment: .leading, spacing: 20) {
                            ForEach(matches) { book in
                                NavigationLink(value: book.id) { BookCover(book: book) }.buttonStyle(.plain).accessibilityIdentifier("book-" + book.title)
                                    .contextMenu {
                                        Button("Rename notebook") { revisedTitle = book.title; renaming = book }
                                        Button("Delete notebook", role: .destructive) { deleting = book }
                                    }
                            }
                        }
                    }
                }.padding(24).frame(maxWidth: 1080)
                .environment(\.colorScheme, .light)
            }
            .frame(maxWidth: .infinity).background(Color.parchment).foregroundStyle(Color.graphite)
            .navigationDestination(for: UUID.self) { id in
                if let current = library.books.first(where: { $0.id == id }) {
                    Editor(book: Binding(get: { library.books.first(where: { $0.id == id }) ?? current }, set: { library.update($0) }))
                        .onDisappear { library.flushAll() }
                }
            }
        }
        .disabled(readingPDF)
        .overlay { if readingPDF { ProgressView("Importing PDF…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
        .fileImporter(isPresented: $pickingPDF, allowedContentTypes: [.pdf]) { result in
            Task {
                readingPDF = true
                defer { readingPDF = false }
                do {
                    let imported = try await PDFExchange.readFile(result.get())
                    try library.importPDF(imported)
                    route.append(imported.book.id)
                } catch where (error as NSError).code == NSUserCancelledError { }
                catch { library.problem = error.localizedDescription }
            }
        }
        .sheet(isPresented: $creating) {
            NewBook { title, cover, stock in
                if let id = library.create(title: title, cover: cover, stock: stock) {
                    creating = false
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
}

struct NewBook: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingTitle: Bool
    @State private var title = ""
    @State private var cover = Cover.fern
    @State private var stock = Stock.ruled
    let save: (String, Cover, Stock) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("New notebook").font(.system(.largeTitle, design: .serif))
            TextField("Notebook title", text: $title).textFieldStyle(.roundedBorder).accessibilityIdentifier("notebookTitle")
                .focused($editingTitle)
                .onSubmit { if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { save(title, cover, stock) } }
            Picker("Cover", selection: $cover) { ForEach(Cover.allCases) { Text($0.rawValue.capitalized).tag($0) } }
            Picker("Paper", selection: $stock) { ForEach(Stock.allCases) { Text($0.label).tag($0) } }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create") { save(title, cover, stock) }.buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(28).frame(idealWidth: 370).onAppear { editingTitle = true }.presentationDetents([.medium, .large])
    }
}
