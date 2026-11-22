#if os(macOS)
import SwiftUI
import XCTest
@testable import Folio

@MainActor
final class MacInlineInputTests: XCTestCase {
    func testNativeCaretAcceptsTypingInThePageView() async throws {
        var recorded = ""
        let field = InlineTextInput(value: "", scale: 1, accept: { _ in true }, changed: { recorded = $0 })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 80),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: field)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        let input = try XCTUnwrap(findInput(in: host))
        XCTAssertTrue(window.firstResponder === input)
        input.insertText("at the caret", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(recorded, "at the caret")
    }

    private func findInput(in view: NSView) -> NSTextView? {
        if let input = view as? InlineTextInput.Input { return input }
        return view.subviews.lazy.compactMap { self.findInput(in: $0) }.first
    }
}
#endif
