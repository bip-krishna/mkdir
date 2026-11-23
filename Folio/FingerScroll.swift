#if os(iOS)
import SwiftUI
import UIKit

/// The notebook's scroll view owns finger pans. Keep Pencil drags with the
/// writing tool, including the eraser and lasso, which use raw Pencil samples.
struct FingerScroll: UIViewRepresentable {
    let fingersOnly: Bool
    @Binding var zoom: CGFloat

    func makeUIView(context: Context) -> Observer { Observer() }
    func updateUIView(_ view: Observer, context: Context) {
        view.fingersOnly = fingersOnly
        view.zoom = $zoom
        view.attach()
    }
    static func dismantleUIView(_ view: Observer, coordinator: ()) { view.detach() }

    final class Observer: UIView {
        var zoom: Binding<CGFloat>?
        var fingersOnly = false {
            didSet { if oldValue != fingersOnly { configurePan() } }
        }
        private weak var scroll: UIScrollView?
        private lazy var pinch: NotebookPagePinch = {
            let gesture = NotebookPagePinch(target: self, action: #selector(magnify))
            gesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            gesture.cancelsTouchesInView = false
            return gesture
        }()
        private var startZoom: CGFloat?
        private var focalPoint = CGPoint.zero
        private var pinchSize = CGSize.zero
        private var zoomGeneration = 0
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
            parent.addGestureRecognizer(pinch)
            configurePan()
        }

        private func configurePan() {
            guard let pan = scroll?.panGestureRecognizer else { return }
            let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
            let types = originalTypes.isEmpty ? [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) } : originalTypes
            pan.allowedTouchTypes = fingersOnly ? types.filter { $0 != pencil } : originalTypes
            pan.cancelsTouchesInView = fingersOnly ? false : originalCancelsTouches
        }

        @objc private func magnify() {
            guard let scroll, let zoom else { return }
            if startZoom == nil {
                startZoom = zoom.wrappedValue
                focalPoint = pinch.location(in: scroll)
                pinchSize = scroll.contentSize
            }
            guard let startZoom, pinchSize.width > 0, pinchSize.height > 0 else { return }
            let center = pinch.location(in: scroll)
            let viewportPoint = CGPoint(x: center.x - scroll.contentOffset.x, y: center.y - scroll.contentOffset.y)
            let updated = pageZoom(startZoom * pinch.scale)
            if pinch.state == .ended || pinch.state == .cancelled { self.startZoom = nil }
            guard updated != zoom.wrappedValue else { return }
            zoom.wrappedValue = updated
            zoomGeneration += 1
            let generation = zoomGeneration
            let position = CGPoint(x: focalPoint.x / pinchSize.width, y: focalPoint.y / pinchSize.height)
            DispatchQueue.main.async { [weak self, weak scroll] in
                guard let self, let scroll, self.scroll === scroll, self.zoomGeneration == generation else { return }
                scroll.layoutIfNeeded()
                let inset = scroll.adjustedContentInset
                let size = scroll.contentSize
                let maxX = max(-inset.left, size.width + inset.right - scroll.bounds.width)
                let maxY = max(-inset.top, size.height + inset.bottom - scroll.bounds.height)
                scroll.contentOffset = CGPoint(
                    x: max(-inset.left, min(maxX, position.x * size.width - viewportPoint.x)),
                    y: max(-inset.top, min(maxY, position.y * size.height - viewportPoint.y)))
            }
        }

        func detach() {
            guard let scroll else { return }
            scroll.removeGestureRecognizer(pinch)
            startZoom = nil
            scroll.panGestureRecognizer.allowedTouchTypes = originalTypes
            scroll.panGestureRecognizer.cancelsTouchesInView = originalCancelsTouches
            self.scroll = nil
        }
    }
}

final class NotebookPagePinch: UIPinchGestureRecognizer {}
#endif
