import SwiftUI

// Native text views supply the caret, selection, keyboard and input-method support.
// Zero text-container padding keeps the insertion point in page coordinates.
#if os(iOS)
struct InlineTextInput: UIViewRepresentable {
    let value: String
    let scale: CGFloat
    var ink: CGColor = Pigment.graphite.color
    let accept: (String) -> Bool
    let changed: (String) -> Void

    final class Input: UITextView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }
    }
    class Coordinator: NSObject, UITextViewDelegate {
        var parent: InlineTextInput
        init(_ parent: InlineTextInput) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.changed(textView.text) }
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            text.isEmpty || parent.accept((textView.text as NSString).replacingCharacters(in: range, with: text))
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Input {
        let input = Input()
        input.delegate = context.coordinator
        input.backgroundColor = .clear
        input.isScrollEnabled = false
        if #available(iOS 18.0, *) { input.mathExpressionCompletionType = .yes }
        input.textContainerInset = .zero
        input.textContainer.lineFragmentPadding = 0
        input.accessibilityIdentifier = "inlineText"
        input.accessibilityLabel = "Text on page"
        return input
    }
    func updateUIView(_ view: Input, context: Context) {
        context.coordinator.parent = self
        view.textColor = UIColor(cgColor: ink)
        view.tintColor = view.textColor
        view.font = UIFont(name: "Georgia", size: 17 * scale)
        if view.text != value && view.markedTextRange == nil { view.text = value }
    }
}
#else
struct InlineTextInput: NSViewRepresentable {
    let value: String
    let scale: CGFloat
    var ink: CGColor = Pigment.graphite.color
    let accept: (String) -> Bool
    let changed: (String) -> Void

    final class Input: NSTextView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { window.makeFirstResponder(self) }
        }
    }
    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: InlineTextInput
        init(_ parent: InlineTextInput) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            if let input = notification.object as? NSTextView { parent.changed(input.string) }
        }
        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
            guard let text, !text.isEmpty else { return true }
            return parent.accept((textView.string as NSString).replacingCharacters(in: range, with: text))
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> Input {
        let input = Input()
        input.delegate = context.coordinator
        input.isRichText = false
        input.allowsUndo = true
        input.drawsBackground = false
        if #available(macOS 15.0, *) { input.mathExpressionCompletionType = .yes }
        input.textContainerInset = .zero
        input.textContainer?.lineFragmentPadding = 0
        input.textContainer?.widthTracksTextView = true
        input.setAccessibilityIdentifier("inlineText")
        input.setAccessibilityLabel("Text on page")
        return input
    }
    func updateNSView(_ view: Input, context: Context) {
        context.coordinator.parent = self
        view.textColor = NSColor(cgColor: ink)
        view.insertionPointColor = view.textColor ?? .textColor
        view.font = NSFont(name: "Georgia", size: 17 * scale)
        if view.string != value && !view.hasMarkedText() { view.string = value }
    }
}
#endif
