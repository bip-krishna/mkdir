#if os(macOS)
import AppKit
import SwiftUI

struct TrackpadZoom: NSViewRepresentable {
    let symmetric: Bool
    let zoom: Binding<CGFloat>
    let preview: PageZoomPreview
    let jump: CanvasJump?

    func makeNSView(context: Context) -> Observer { Observer() }

    func updateNSView(_ view: Observer, context: Context) {
        view.symmetric = symmetric
        view.zoom = zoom
        view.preview = preview
        view.jump = jump
        view.attach()
        view.scheduleJump()
    }

    static func dismantleNSView(_ view: Observer, coordinator: ()) { view.detach() }

    final class Observer: NSView {
        override var isFlipped: Bool { true }
        var symmetric = false
        var zoom: Binding<CGFloat>?
        var preview: PageZoomPreview?
        var jump: CanvasJump?
        private var finishedJump: UUID?
        private weak var container: NSScrollView?
        private lazy var pinch = NSMagnificationGestureRecognizer(target: self, action: #selector(trackMagnification))
        private var session: PagePinch?
        private var pending: (PagePinch, CGPoint, CGFloat)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { detach() } else { attach() }
        }

        override func layout() {
            super.layout()
            attach()
            scheduleJump()
            if let pending {
                DispatchQueue.main.async { [weak self] in self?.finish(pending, waitForResize: true) }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func attach() {
            guard window != nil, let parent = enclosingScrollView, parent !== container else { return }
            detach()
            container = parent
            parent.addGestureRecognizer(pinch)
        }

        @objc private func trackMagnification() {
            guard let scroll = container, let document = scroll.documentView, let zoom, let preview else { return }
            let clip = scroll.contentView
            let location = pinch.location(in: clip)
            let x = location.x - clip.bounds.minX
            let y = location.y - clip.bounds.minY
            let screen = CGPoint(x: x, y: clip.isFlipped ? y : clip.bounds.height - y)
            let point = pinch.location(in: self)
            if pinch.state == .began {
                session = PagePinch(zoom: zoom.wrappedValue, anchor: point, contentSize: document.frame.size, symmetric: symmetric)
            }
            guard let session else { return }
            let target = pageZoom(session.zoom * (1 + pinch.magnification))
            switch pinch.state {
            case .began, .changed:
                preview.transform = session.preview(factor: target / session.zoom, target: point)
            case .ended:
                self.session = nil
                guard target != session.zoom else { preview.transform = .identity; return }
                let update = (session, screen, target)
                pending = update
                zoom.wrappedValue = target
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.finish(update, waitForResize: false)
                }
            case .cancelled, .failed:
                self.session = nil
                preview.transform = .identity
            default: break
            }
        }

        private func finish(_ update: (PagePinch, CGPoint, CGFloat), waitForResize: Bool) {
            let (session, screen, target) = update
            guard pending?.2 == target, let scroll = container, let document = scroll.documentView else { return }
            scroll.layoutSubtreeIfNeeded()
            let size = document.frame.size
            guard !waitForResize || size != session.contentSize else { return }
            let offset = session.offset(in: size, screenAnchor: screen, zoom: target)
            pending = nil
            move(scroll, to: offset, height: size.height)
            preview?.transform = .identity
        }

        func scheduleJump() {
            guard let jump, jump.id != finishedJump else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.container,
                      let size = scroll.documentView?.frame.size, self.pending == nil,
                      jump.id != self.finishedJump, self.jump?.id == jump.id,
                      size.width > jump.point.x, size.height > jump.point.y else { return }
                self.finishedJump = jump.id
                let clip = scroll.contentView
                self.move(scroll, to: CGPoint(x: jump.point.x - clip.bounds.width / 2, y: jump.point.y - clip.bounds.height / 2),
                          height: size.height)
            }
        }

        private func move(_ scroll: NSScrollView, to offset: CGPoint, height: CGFloat) {
            let clip = scroll.contentView
            let origin = CGPoint(x: offset.x, y: clip.isFlipped ? offset.y : height - offset.y - clip.bounds.height)
            clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
            scroll.reflectScrolledClipView(clip)
        }

        func detach() {
            guard let container else { return }
            container.removeGestureRecognizer(pinch)
            self.container = nil
            session = nil
            pending = nil
            let visual = preview
            DispatchQueue.main.async { visual?.transform = .identity }
        }
    }
}
#endif
