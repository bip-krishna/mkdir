#if os(iOS)
import SwiftUI
import UIKit

/// The notebook's scroll view owns finger pans. Keep Pencil drags with the
/// writing tool, including the eraser and lasso, which use raw Pencil samples.
struct PencilPagePan: UIViewRepresentable {
    let turnPage: (Int) -> Bool

    func makeUIView(context: Context) -> Observer { Observer() }
    func updateUIView(_ view: Observer, context: Context) {
        view.turnPage = turnPage
        view.attach()
    }
    static func dismantleUIView(_ view: Observer, coordinator: ()) { view.detach() }

    final class Observer: UIView {
        var turnPage: ((Int) -> Bool)?
        private weak var scroll: UIScrollView?
        private var originalTypes: [NSNumber] = []
        private var originalBounce = false
        private var startedAtTop = false
        private var startedAtBottom = false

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
            originalBounce = parent.alwaysBounceVertical
            let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
            let types = originalTypes.isEmpty ? [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) } : originalTypes
            pan.allowedTouchTypes = types.filter { $0 != pencil }
            parent.alwaysBounceVertical = true
            pan.addTarget(self, action: #selector(panned))
        }

        func detach() {
            guard let scroll else { return }
            scroll.panGestureRecognizer.removeTarget(self, action: #selector(panned))
            scroll.panGestureRecognizer.allowedTouchTypes = originalTypes
            scroll.alwaysBounceVertical = originalBounce
            self.scroll = nil
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            guard let scroll else { return }
            let top = -scroll.adjustedContentInset.top
            let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            switch pan.state {
            case .began:
                startedAtTop = scroll.contentOffset.y <= top + 2
                startedAtBottom = scroll.contentOffset.y >= bottom - 2
            case .ended:
                let drag = pan.translation(in: scroll)
                guard abs(drag.y) >= 64, abs(drag.y) > 1.3 * abs(drag.x) else { return }
                let direction = drag.y < 0 ? 1 : -1
                guard (direction > 0 ? startedAtBottom : startedAtTop), turnPage?(direction) == true else { return }
                // Use the incoming page's dimensions, including mixed-size PDFs.
                DispatchQueue.main.async { [weak scroll] in
                    guard let scroll else { return }
                    scroll.layoutIfNeeded()
                    let inset = scroll.adjustedContentInset
                    let end = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: direction > 0 ? -inset.top : end), animated: false)
                }
            default:
                break
            }
        }
    }
}
#endif
