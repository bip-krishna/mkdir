#if os(iOS)
import PencilKit
import SwiftUI

struct NativeInkCanvas: UIViewRepresentable {
    let pageID: UUID
    let pageSize: CGSize
    let scale: CGFloat
    let pencilOnly: Bool
    let tool: Tool
    let pigment: Pigment
    let nib: CGFloat
    let penTip: InkPenTip
    var onCommit: (UUID, Mark) -> Void
    var onFingerTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(pageID: pageID, onCommit: onCommit)
    }

    func makeUIView(context: Context) -> Canvas {
        let canvas = Canvas()
        canvas.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: canvas, action: #selector(Canvas.tapped(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        tap.cancelsTouchesInView = false
        canvas.addGestureRecognizer(tap)
        canvas.graphTap = tap
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.bounces = false
        canvas.minimumZoomScale = 0.01
        canvas.maximumZoomScale = 100
        canvas.maximumSupportedContentVersion = .version2
        canvas.showsHorizontalScrollIndicator = false
        canvas.showsVerticalScrollIndicator = false
        return canvas
    }

    func updateUIView(_ canvas: Canvas, context: Context) {
        canvas.onFingerTap = onFingerTap
        canvas.graphTap?.isEnabled = pencilOnly && tool == .pen
        let coordinator = context.coordinator
        coordinator.onCommit = onCommit
        let policy: PKCanvasViewDrawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if canvas.drawingPolicy != policy { canvas.drawingPolicy = policy }
        if canvas.pageSize != pageSize || canvas.zoomScale != scale {
            canvas.pageSize = pageSize
            canvas.contentSize = CGSize(width: pageSize.width * canvas.zoomScale, height: pageSize.height * canvas.zoomScale)
            canvas.setZoomScale(scale, animated: false)
            canvas.setContentOffset(.zero, animated: false)
        }
        if tool == .pen || tool == .highlight {
            let brush = Brush(highlighted: tool == .highlight, pigment: pigment, width: nib, tip: penTip)
            coordinator.select(brush, on: canvas)
        }
    }

    static func dismantleUIView(_ canvas: Canvas, coordinator: Coordinator) {
        coordinator.finish(on: canvas)
    }

    final class Canvas: PKCanvasView {
        weak var graphTap: UITapGestureRecognizer?
        var onFingerTap: ((CGPoint) -> Void)?
        @objc func tapped(_ tap: UITapGestureRecognizer) {
            let point = tap.location(in: self)
            onFingerTap?(CGPoint(x: point.x / zoomScale, y: point.y / zoomScale))
        }
        var pageSize = CGSize.zero
        // The notebook owns the undo stack for ink, erasing and typed text.
        override var undoManager: UndoManager? { nil }
    }

    struct Brush: Equatable {
        let highlighted: Bool
        let pigment: Pigment
        let width: CGFloat
        let tip: InkPenTip

        var nativeTool: PKInkingTool {
            let type: PKInkingTool.InkType
            if highlighted {
                type = .marker
            } else {
                switch tip {
                case .pen: type = .pen
                case .monoline: type = .monoline
                case .fountain: type = .fountainPen
                }
            }
            return PKInkingTool(type, color: UIColor(cgColor: pigment.color), width: width)
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let pageID: UUID
        var onCommit: (UUID, Mark) -> Void
        private var brush: Brush?
        private var toolStarts: [(date: Date, brush: Brush)] = []
        private var activeStart: Date?
        private var receivedCount = 0
        private var confirmed: [Mark] = []
        private var settling: Task<Void, Never>?

        init(pageID: UUID, onCommit: @escaping (UUID, Mark) -> Void) {
            self.pageID = pageID
            self.onCommit = onCommit
        }

        func select(_ newBrush: Brush, on canvas: PKCanvasView) {
            guard brush != newBrush else { return }
            brush = newBrush
            canvas.tool = newBrush.nativeTool
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            guard let brush else { return }
            let date = Date()
            activeStart = date
            toolStarts.append((date, brush))
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            let state = canvasView.drawingGestureRecognizer.state
            endUse(on: canvasView, cancelled: state == .cancelled || state == .failed)
        }

        func endUse(on canvas: PKCanvasView, cancelled: Bool) {
            if cancelled, let activeStart {
                toolStarts.removeAll { $0.date == activeStart }
            }
            activeStart = nil
            canvasViewDrawingDidChange(canvas)
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            captureConfirmed(from: canvasView)
            guard activeStart == nil, toolStarts.isEmpty, receivedCount > 0 else { return }

            // The synchronous paper canvas takes ownership in this transaction.
            // PencilKit stays empty between gestures, including when a popover
            // obscures the page. Its Metal tiles never replay saved handwriting.
            receivedCount = 0
            canvasView.drawing = PKDrawing()
            publish()
            settling?.cancel()
            settling = nil
        }

        private func captureConfirmed(from canvas: PKCanvasView) {
            let strokes = canvas.drawing.strokes
            guard strokes.count > receivedCount, let brush else { return }
            for stroke in strokes.dropFirst(receivedCount) {
                // A second stroke can begin before the first has final pressure.
                let started = stroke.path.creationDate
                let index = toolStarts.indices.min {
                    abs(toolStarts[$0].date.timeIntervalSince(started)) < abs(toolStarts[$1].date.timeIntervalSince(started))
                }
                let settings = index.map { toolStarts[$0].brush } ?? brush
                if let index { toolStarts.removeFirst(index + 1) }
                let mark = Mark(pencilStroke: stroke, pageScale: 1, pigment: settings.pigment,
                                width: settings.width, highlighted: stroke.ink.inkType == .marker)
                confirmed.append(mark)
            }
            receivedCount = strokes.count
        }

        private func publish() {
            let completed = confirmed
            confirmed.removeAll(keepingCapacity: true)
            for mark in completed { onCommit(pageID, mark) }
        }

        func finish(on canvas: PKCanvasView) {
            // Navigation can detach the live surface while another stroke waits
            // for pressure. Save every confirmed stroke against its original leaf.
            activeStart = nil
            captureConfirmed(from: canvas)
            publish()
            guard !toolStarts.isEmpty else {
                canvas.delegate = nil
                return
            }
            settling = Task { @MainActor [self, canvas] in
                try? await Task.sleep(for: .seconds(2))
                captureConfirmed(from: canvas)
                publish()
                canvas.delegate = nil
                settling = nil
            }
        }
    }
}
#endif
