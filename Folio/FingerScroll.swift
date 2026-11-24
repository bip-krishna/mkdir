#if os(iOS)
import PencilKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The outer scroll view owns finger navigation. PencilKit owns writing.
struct FingerScroll: UIViewRepresentable {
    let fingersOnly: Bool
    let canPinch: Bool
    let symmetric: Bool
    let zoom: Binding<CGFloat>
    let preview: PageZoomPreview
    let jump: CanvasJump?

    func makeUIView(context: Context) -> Observer { Observer() }
    func updateUIView(_ view: Observer, context: Context) {
        view.fingersOnly = fingersOnly
        view.canPinch = canPinch
        view.jump = jump
        view.symmetric = symmetric
        view.zoom = zoom
        view.preview = preview
        view.attach()
        view.scheduleFinish()
    }
    static func dismantleUIView(_ view: Observer, coordinator: ()) { view.detach() }

    final class Observer: UIView, UIGestureRecognizerDelegate {
        var zoom: Binding<CGFloat>?
        var preview: PageZoomPreview?
        var symmetric = false
        var jump: CanvasJump?
        var canPinch = false {
            didSet {
                if oldValue != canPinch { pinch.isEnabled = canPinch; configurePan() }
            }
        }
        private var finishedJump: UUID?
        var fingersOnly = false {
            didSet { if oldValue != fingersOnly { configurePan() } }
        }
        private weak var scroll: UIScrollView?
        private lazy var pinch: NotebookPagePinch = {
            let gesture = NotebookPagePinch(target: self, action: #selector(magnify))
            gesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            gesture.cancelsTouchesInView = false
            gesture.delegate = self
            return gesture
        }()
        private var session: PagePinch?
        private var lastScreenPoint = CGPoint.zero
        private var pending: (PagePinch, CGPoint, CGFloat)?
        private var pinchFrame: UIView?
        private var sizeObservation: NSKeyValueObservation?
        private var finishScheduled = false
        private var originalTypes: [NSNumber] = []
        private var originalCancelsTouches = true
        private var originalTouchLimit = Int.max

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { attach() }
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            attach()
            scheduleFinish()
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
            originalTouchLimit = pan.maximumNumberOfTouches
            parent.addGestureRecognizer(pinch)
            pinch.isEnabled = canPinch
            configurePan()
            sizeObservation = parent.observe(\.contentSize, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in self?.scheduleFinish() }
            }
        }

        private func configurePan() {
            guard let pan = scroll?.panGestureRecognizer else { return }
            let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
            let types = originalTypes.isEmpty ? [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) } : originalTypes
            pan.allowedTouchTypes = fingersOnly ? types.filter { $0 != pencil } : originalTypes
            pan.cancelsTouchesInView = fingersOnly ? false : originalCancelsTouches
            pan.maximumNumberOfTouches = canPinch ? 1 : originalTouchLimit
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if otherGestureRecognizer === scroll?.panGestureRecognizer { return true }
            guard let canvas = otherGestureRecognizer.view as? PKCanvasView else { return false }
            return canvas.drawingPolicy == .pencilOnly && otherGestureRecognizer === canvas.drawingGestureRecognizer
        }

        @objc private func magnify() {
            guard let scroll, let zoom, let preview else { return }
            let contentPoint = pinch.location(in: scroll)
            let screenPoint = CGPoint(x: contentPoint.x - scroll.contentOffset.x, y: contentPoint.y - scroll.contentOffset.y)
            if pinch.state == .began {
                removePinchFrame()
                scroll.setContentOffset(scroll.contentOffset, animated: false)
                session = PagePinch(zoom: zoom.wrappedValue, anchor: pinch.location(in: self),
                                    contentSize: scroll.contentSize, symmetric: symmetric)
            }
            guard let session else { return }
            switch pinch.state {
            case .began, .changed:
                lastScreenPoint = screenPoint
                let target = pageZoom(session.zoom * pinch.scale)
                preview.transform = session.preview(factor: target / session.zoom, target: pinch.location(in: self))
            case .ended:
                let target = pageZoom(session.zoom * pinch.scale)
                self.session = nil
                guard target != session.zoom else { preview.transform = .identity; return }
                holdPinchFrame(in: scroll)
                pending = (session, lastScreenPoint, target)
                zoom.wrappedValue = target
                scheduleFinish()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    if self?.pending?.2 == target {
                        self?.finishAfterLayout(waitForResize: false)
                    }
                }
            case .failed, .cancelled:
                self.session = nil
                preview.transform = .identity
            default: break
            }
        }

        func scheduleFinish() {
            guard pending != nil || jump?.id != finishedJump else { return }
            guard !finishScheduled else { return }
            finishScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.finishScheduled = false
                self.finishAfterLayout()
                self.finishJump()
            }
        }

        private func finishAfterLayout(waitForResize: Bool = true) {
            guard let scroll, let (session, screenPoint, target) = pending else { return }
            scroll.layoutIfNeeded()
            let size = scroll.contentSize
            // The hosting view can update before the native scroll content.
            guard !waitForResize || size != session.contentSize else { return }
            let point = session.offset(in: size, screenAnchor: screenPoint, zoom: target)
            pending = nil
            move(scroll, to: point)
            preview?.transform = .identity
            if let frame = pinchFrame {
                // Let SwiftUI present the resized page and the corrected offset together.
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(34)) { [weak self, weak frame] in
                    guard let self, let frame, self.pinchFrame === frame else { return }
                    self.removePinchFrame()
                }
            }
        }

        private func holdPinchFrame(in scroll: UIScrollView) {
            guard let host = scroll.superview,
                  let frame = scroll.snapshotView(afterScreenUpdates: false) else { return }
            frame.frame = scroll.convert(scroll.bounds, to: host)
            frame.isUserInteractionEnabled = false
            frame.accessibilityElementsHidden = true
            host.insertSubview(frame, aboveSubview: scroll)
            pinchFrame = frame
        }

        private func removePinchFrame() {
            pinchFrame?.removeFromSuperview()
            pinchFrame = nil
        }

        private func finishJump() {
            guard let scroll, let jump, jump.id != finishedJump, pending == nil,
                  scroll.contentSize.width > jump.point.x, scroll.contentSize.height > jump.point.y else { return }
            finishedJump = jump.id
            move(scroll, to: CGPoint(x: jump.point.x - scroll.bounds.width / 2,
                                     y: jump.point.y - scroll.bounds.height / 2))
        }

        private func move(_ scroll: UIScrollView, to point: CGPoint) {
            let inset = scroll.adjustedContentInset
            let maxX = max(-inset.left, scroll.contentSize.width + inset.right - scroll.bounds.width)
            let maxY = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
            scroll.contentOffset = CGPoint(x: max(-inset.left, min(maxX, point.x)),
                                           y: max(-inset.top, min(maxY, point.y)))
        }

        func detach() {
            guard let scroll else { return }
            removePinchFrame()
            scroll.removeGestureRecognizer(pinch)
            sizeObservation = nil
            session = nil
            pending = nil
            let visual = preview
            DispatchQueue.main.async { visual?.transform = .identity }
            scroll.panGestureRecognizer.allowedTouchTypes = originalTypes
            scroll.panGestureRecognizer.cancelsTouchesInView = originalCancelsTouches
            scroll.panGestureRecognizer.maximumNumberOfTouches = originalTouchLimit
            self.scroll = nil
        }
    }
}

/// Starts zoom from two finger touches without waiting for an ink gesture.
final class NotebookPagePinch: UIGestureRecognizer {
    private var fingers: [UITouch] = []
    private var initialSpan: CGFloat = 0
    private var center = CGPoint.zero
    private(set) var scale: CGFloat = 1

    override func location(in view: UIView?) -> CGPoint {
        guard let source = self.view else { return .zero }
        return source.convert(center, to: view ?? source.window)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if fingers.count == 2 { ignore(touch, for: event) } else { fingers.append(touch) }
        }
        guard fingers.count == 2, initialSpan == 0 else { return }
        initialSpan = max(1, measureSpan())
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard fingers.count == 2 else { return }
        let span = measureSpan()
        scale = span / initialSpan
        if state == .possible {
            if abs(span - initialSpan) >= 4 { state = .began }
        } else if state == .began || state == .changed {
            state = .changed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard fingers.contains(where: touches.contains) else { return }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        fingers.removeAll()
        initialSpan = 0
        center = .zero
        scale = 1
    }

    private func measureSpan() -> CGFloat {
        let first = fingers[0].location(in: view)
        let second = fingers[1].location(in: view)
        center = CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2)
        return hypot(second.x - first.x, second.y - first.y)
    }
}
#endif
