import SwiftUI

struct Editor: View {
    @Binding var book: Book
    var body: some View {
        TextEditor(text: $book.pages[0].text).padding().navigationTitle(book.title)
    }
}
