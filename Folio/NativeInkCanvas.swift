#if os(iOS)
import PencilKit
import SwiftUI

struct NativeInkCanvas: UIViewRepresentable {
    let pageID: UUID
    let pageSize: CGSize
    let scale: CGFloat
    let marks: [Mark]
    let tool: Tool
    let pigment: Pigment
    let nib: CGFloat
    let penTip: InkPenTip
    var onCommit: (UUID, Mark) -> Void

    // Older and cross-platform marks can be interleaved with PencilKit strokes.
    // Keep their original z-order. PencilKit owns the uninterrupted top ink layer.
    static func nativeTail(of marks: [Mark]) -> ArraySlice<Mark> {
        let start = marks.lastIndex { $0.pencilDrawing == nil }.map { $0 + 1 } ?? marks.startIndex
        return marks[start...]
    }

    static func underlay(for page: Leaf) -> Leaf {
        guard let marks = page.ink else { return page }
        let split = nativeTail(of: marks).startIndex
        guard split < marks.endIndex else { return page }
        var paper = page
        paper.ink = Array(marks[..<split])
        return paper
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(pageID: pageID, onCommit: onCommit)
    }

    func makeUIView(context: Context) -> Canvas {
        let canvas = Canvas()
        canvas.delegate = context.coordinator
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
        let coordinator = context.coordinator
        coordinator.onCommit = onCommit
        let pencilOnly = canvas.traitCollection.userInterfaceIdiom == .pad && UIPencilInteraction.prefersPencilOnlyDrawing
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
        coordinator.display(Self.nativeTail(of: marks), on: canvas)
    }

    static func dismantleUIView(_ canvas: Canvas, coordinator: Coordinator) {
        coordinator.finish(on: canvas)
    }

    final class Canvas: PKCanvasView {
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
        private var displayed: [Mark] = []
        private var deferredDisplay: [Mark]?
        private var brush: Brush?
        private var toolStarts: [(date: Date, brush: Brush)] = []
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

        func display(_ marks: ArraySlice<Mark>, on canvas: PKCanvasView) {
            guard !marks.elementsEqual(displayed, by: { $0.id == $1.id && $0.pencilDrawing == $1.pencilDrawing }) else {
                deferredDisplay = nil
                return
            }
            // Overwriting PKDrawing discards in-flight pressure estimates. Hold an
            // undo, lasso move or erasure until the stroke has landed or cancelled.
            if !toolStarts.isEmpty || canvas.drawing.strokes.count > displayed.count {
                deferredDisplay = Array(marks)
            } else {
                replaceDrawing(Array(marks), on: canvas)
            }
        }

        private func replaceDrawing(_ marks: [Mark], on canvas: PKCanvasView) {
            displayed = marks
            deferredDisplay = nil
            canvas.drawing = PKDrawing(strokes: marks.compactMap { $0.pencilDrawing?.strokes.first })
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            guard let brush else { return }
            toolStarts.append((Date(), brush))
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            let state = canvasView.drawingGestureRecognizer.state
            if state == .cancelled || state == .failed {
                _ = toolStarts.popLast()
                if toolStarts.isEmpty, let deferredDisplay { replaceDrawing(deferredDisplay, on: canvasView) }
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let strokes = canvasView.drawing.strokes
            guard strokes.count > displayed.count, let brush else { return }
            var additions: [Mark] = []
            for stroke in strokes.dropFirst(displayed.count) {
                // UIKit can deliver final pressure after a tool change or after
                // the next stroke begins. Match settings to the pen-down time.
                let started = stroke.path.creationDate
                let index = toolStarts.indices.min {
                    abs(toolStarts[$0].date.timeIntervalSince(started)) < abs(toolStarts[$1].date.timeIntervalSince(started))
                }
                let settings = index.map { toolStarts[$0].brush } ?? brush
                if let index { toolStarts.removeFirst(index + 1) }
                let mark = Mark(pencilStroke: stroke, pageScale: 1, pigment: settings.pigment,
                                width: settings.width, highlighted: stroke.ink.inkType == .marker)
                additions.append(mark)
            }
            displayed.append(contentsOf: additions)
            if let deferred = deferredDisplay {
                let combined = deferred + additions
                if toolStarts.isEmpty { replaceDrawing(combined, on: canvasView) }
                else { deferredDisplay = combined }
            }
            for mark in additions { onCommit(pageID, mark) }
            if toolStarts.isEmpty {
                settling?.cancel()
                settling = nil
            }
        }

        func finish(on canvas: PKCanvasView) {
            canvasViewDrawingDidChange(canvas)
            guard !toolStarts.isEmpty else {
                canvas.delegate = nil
                return
            }
            // Retain this page's canvas and callback across a page change until
            // PencilKit publishes delayed force. A cancelled stroke has no callback.
            settling = Task { @MainActor [self, canvas] in
                try? await Task.sleep(for: .seconds(2))
                canvasViewDrawingDidChange(canvas)
                canvas.delegate = nil
                settling = nil
            }
        }
    }
}
#endif
