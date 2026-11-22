#if os(iOS)
import SwiftUI
import UIKit

/// The notebook's scroll view owns finger pans. Keep Pencil drags with the
/// writing tool, including the eraser and lasso, which use raw Pencil samples.
struct FingerScroll: UIViewRepresentable {
    func makeUIView(context: Context) -> Observer { Observer() }
    func updateUIView(_ view: Observer, context: Context) {
        view.attach()
    }
    static func dismantleUIView(_ view: Observer, coordinator: ()) { view.detach() }

    final class Observer: UIView {
        private weak var scroll: UIScrollView?
        private var originalTypes: [NSNumber] = []
        private var originalCancelsTouches = true

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { attach() }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            attach()
        }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

        func attach() {
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let parent = ancestor as? UIScrollView, scroll !== parent else { return }
            detach()
            scroll = parent
            let pan = parent.panGestureRecognizer
            originalTypes = pan.allowedTouchTypes
            originalCancelsTouches = pan.cancelsTouchesInView
            let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
            let types = originalTypes.isEmpty ? [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) } : originalTypes
            pan.allowedTouchTypes = types.filter { $0 != pencil }
            pan.cancelsTouchesInView = false
        }

        func detach() {
            guard let scroll else { return }
            scroll.panGestureRecognizer.allowedTouchTypes = originalTypes
            scroll.panGestureRecognizer.cancelsTouchesInView = originalCancelsTouches
            self.scroll = nil
        }
    }
}
#endif
