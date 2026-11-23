#if os(iOS)
import PencilKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

enum PlotTouchUpdate {
    case preview(PlotChange)
    case commit(PlotChange)
    case cancel(UUID)
    case open(NotebookPlot)
}

@Observable final class PlotPreview {
    var strokes: [Mark] = []
}

struct MovingGraphInk: View {
    let preview: PlotPreview
    let scale: CGFloat
    let dark: Bool

    var body: some View {
        let strokes = preview.strokes
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.scaleBy(x: scale, y: scale)
                for stroke in strokes { Paper.draw(stroke, in: cg, onDarkPaper: dark) }
            }
        }
    }
}

/// Only direct touches starting on a linked plot participate. Rebase when fingers
/// join or leave, so a drag can become a pinch and continue as a drag.
final class PlotTouchGesture: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var plotAtPoint: ((CGPoint) -> NotebookPlot?)?
    var onUpdate: ((PlotTouchUpdate) -> Void)?
    private var plot: NotebookPlot?
    private var fingers: [UITouch] = []
    private var center = CGPoint.zero
    private var span: CGFloat = 0
    private var translation = CGSize.zero
    private var magnification: CGFloat = 1
    private var tapped = false
    private var singleTouch = true

    init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
        addTarget(self, action: #selector(deliver))
    }

    private var canvas: PKCanvasView? { view as? PKCanvasView }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        if let canvas, other === canvas.drawingGestureRecognizer { return canvas.drawingPolicy != .pencilOnly }
        guard let scroll = other.view as? UIScrollView,
              other === scroll.panGestureRecognizer || other is NotebookPagePinch else { return false }
        return canvas?.isDescendant(of: scroll) == true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        guard let canvas else { return false }
        return canvas.drawingPolicy == .pencilOnly && other === canvas.drawingGestureRecognizer
    }

    private func location(_ touch: UITouch) -> CGPoint {
        let point = touch.location(in: view)
        let scale = canvas?.zoomScale ?? 1
        return CGPoint(x: point.x / scale, y: point.y / scale)
    }

    private func geometry() -> (CGPoint, CGFloat) {
        let a = location(fingers[0])
        guard fingers.count == 2 else { return (a, 0) }
        let b = location(fingers[1])
        return (CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), hypot(b.x - a.x, b.y - a.y))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let incoming = touches.sorted { $0.timestamp < $1.timestamp }
        if fingers.isEmpty {
            guard let first = incoming.first, let selected = plotAtPoint?(location(first)) else {
                state = .failed
                return
            }
            plot = selected
        }
        for touch in incoming {
            if fingers.count < 2 { fingers.append(touch) } else { ignore(touch, for: event) }
        }
        if fingers.count > 1 { singleTouch = false }
        (center, span) = geometry()
    }

    private func advance() {
        let (next, distance) = geometry()
        translation.width += next.x - center.x
        translation.height += next.y - center.y
        if span > 1, distance > 1, let plot {
            magnification = min(plot.range / 0.25, max(plot.range / 1000, magnification * distance / span))
        }
        (center, span) = (next, distance)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !fingers.isEmpty else { return }
        advance()
        if state == .possible {
            if hypot(translation.width, translation.height) > 2 || abs(magnification - 1) > 0.015 { state = .began }
        } else if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !fingers.isEmpty else { return }
        advance()
        fingers.removeAll { touches.contains($0) }
        if fingers.isEmpty {
            if state == .possible {
                tapped = singleTouch && canvas?.drawingPolicy == .pencilOnly
                state = tapped ? .recognized : .failed
            } else {
                state = .ended
            }
        } else {
            (center, span) = geometry()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .cancelled
    }

    @objc private func deliver() {
        guard let plot else { return }
        switch state {
        case .began, .changed:
            onUpdate?(.preview(plot.transform(translation: translation, magnification: magnification)))
        case .ended:
            if tapped { onUpdate?(.open(plot)) }
            else { onUpdate?(.commit(plot.transform(translation: translation, magnification: magnification))) }
        case .cancelled: onUpdate?(.cancel(plot.linkID))
        default: break
        }
    }

    override func reset() {
        super.reset()
        plot = nil
        fingers.removeAll()
        translation = .zero
        magnification = 1
        tapped = false
        singleTouch = true
    }
}
#endif
