import SwiftUI
import UniformTypeIdentifiers

extension View {
    @ViewBuilder
    func pickPDF(isPresented: Binding<Bool>, onSelection: @escaping (Result<URL, Error>) -> Void) -> some View {
        #if os(macOS)
        fileImporter(isPresented: isPresented, allowedContentTypes: [.pdf], onCompletion: onSelection)
        #else
        sheet(isPresented: isPresented) {
            InPlacePDFPicker { url in
                isPresented.wrappedValue = false
                if let url { onSelection(.success(url)) }
            }
        }
        #endif
    }
}

#if os(iOS)
private struct InPlacePDFPicker: UIViewControllerRepresentable {
    let finish: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: false)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let finish: (URL?) -> Void
        init(finish: @escaping (URL?) -> Void) { self.finish = finish }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
    }
}
#endif
