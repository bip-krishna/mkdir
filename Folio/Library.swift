import SwiftUI

enum Stock: String, CaseIterable, Codable, Identifiable {
    case plain, ruled, grid, dots
    var id: Self { self }
    var label: String { rawValue.capitalized }
}

enum Cover: String, CaseIterable, Codable, Identifiable {
    case fern, saffron, clay, indigo
    var id: Self { self }
    var tint: Color {
        switch self {
        case .fern: Color(red: 0.20, green: 0.32, blue: 0.25)
        case .saffron: Color(red: 0.52, green: 0.36, blue: 0.12)
        case .clay: Color(red: 0.54, green: 0.25, blue: 0.19)
        case .indigo: Color(red: 0.24, green: 0.29, blue: 0.43)
        }
    }
}

struct Leaf: Identifiable, Codable {
    var id = UUID()
    var stock: Stock = .ruled
    var text = ""
    // Earlier notebooks have no ink layer.
    var ink: [Mark]?
    var pdfPage: Int?
    var pdfSize: CGSize?
    var size: CGSize { pdfSize ?? CGSize(width: 612, height: 792) }
}

struct Book: Identifiable, Codable {
    var id = UUID()
    var title: String
    var cover: Cover
    var pages: [Leaf]
    var modified = Date()
}

@MainActor @Observable
final class Library {
    private(set) var books: [Book] = []
    private let directory: URL
    var problem: String?
    private var pending: [UUID: Task<Void, Never>] = [:]
    private var dirty: Set<UUID> = []

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Folio/Books")) {
        self.directory = directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                where file.pathExtension == "json" {
                do {
                    let book = try JSONDecoder().decode(Book.self, from: Data(contentsOf: file))
                    guard !book.pages.isEmpty, file.deletingPathExtension().lastPathComponent == book.id.uuidString else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    books.append(book)
                } catch { problem = "Couldn’t read \(file.lastPathComponent). Its file is still in your library." }
            }
            books.sort { $0.modified > $1.modified }
        } catch { problem = error.localizedDescription }
    }

    @discardableResult
    func create(title: String, cover: Cover, stock: Stock) -> UUID? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let book = Book(title: cleanTitle, cover: cover, pages: [Leaf(stock: stock)])
        return insert(book) ? book.id : nil
    }

    func sourceURL(for id: UUID) -> URL { directory.appending(path: id.uuidString + ".pdf") }

    func importPDF(_ pdf: ImportedPDF) throws {
        let url = sourceURL(for: pdf.book.id)
        try pdf.data.write(to: url, options: .atomic)
        do { try write(pdf.book) } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        books.insert(pdf.book, at: 0)
    }

    private func insert(_ book: Book) -> Bool {
        do {
            try write(book)
            books.insert(book, at: 0)
            return true
        } catch { problem = error.localizedDescription; return false }
    }

    func update(_ book: Book) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        var updated = book
        updated.modified = Date()
        books[index] = updated
        dirty.insert(book.id)
        pending[book.id]?.cancel()
        pending[book.id] = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            flush(book.id)
        }
    }

    func rename(_ id: UUID, to title: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var book = books.first(where: { $0.id == id }) else { return }
        book.title = name
        update(book)
        flush(id)
    }

    func delete(_ id: UUID) {
        guard books.contains(where: { $0.id == id }) else { return }
        do {
            try FileManager.default.removeItem(at: directory.appending(path: id.uuidString + ".json"))
            pending.removeValue(forKey: id)?.cancel()
            dirty.remove(id)
            books.removeAll { $0.id == id }
            let background = sourceURL(for: id)
            if FileManager.default.fileExists(atPath: background.path) { try FileManager.default.removeItem(at: background) }
        } catch { problem = error.localizedDescription }
    }

    func flushAll() { for id in Array(dirty) { flush(id) } }

    private func flush(_ id: UUID) {
        pending.removeValue(forKey: id)?.cancel()
        guard dirty.contains(id), let book = books.first(where: { $0.id == id }) else { return }
        do { try write(book); dirty.remove(id) } catch { problem = error.localizedDescription }
    }

    private func write(_ book: Book) throws {
        try JSONEncoder().encode(book).write(to: directory.appending(path: book.id.uuidString + ".json"), options: .atomic)
    }
}
