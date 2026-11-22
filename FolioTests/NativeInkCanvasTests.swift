#if os(iOS)
import PencilKit
import XCTest
@testable import Folio

@MainActor
final class NativeInkCanvasTests: XCTestCase {
    private let pen = NativeInkCanvas.Brush(highlighted: false, pigment: .ocean, width: 3, tip: .pen)

    private func stroke(at point: CGPoint, date: Date = Date()) -> PKStroke {
        let samples = [point, CGPoint(x: point.x + 18, y: point.y + 7)].enumerated().map { index, location in
            PKStrokePoint(location: location, timeOffset: Double(index) / 90, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: pen.nativeTool.ink, path: PKStrokePath(controlPoints: samples, creationDate: date))
    }

    func testGraphInputAllowsPencilKitToWriteDuringAFingerGesture() {
        let scroll = UIScrollView()
        let canvas = NativeInkCanvas.Canvas()
        scroll.addSubview(canvas)
        canvas.drawingPolicy = .pencilOnly
        let touch = canvas.plotTouch
        canvas.addGestureRecognizer(touch)
        XCTAssertEqual(touch.allowedTouchTypes, [NSNumber(value: UITouch.TouchType.direct.rawValue)])
        XCTAssertFalse(touch.cancelsTouchesInView)
        XCTAssertTrue(touch.gestureRecognizer(touch, shouldRecognizeSimultaneouslyWith: canvas.drawingGestureRecognizer))
        XCTAssertFalse(touch.gestureRecognizer(touch, shouldBeRequiredToFailBy: canvas.drawingGestureRecognizer))
        XCTAssertTrue(touch.gestureRecognizer(touch, shouldBeRequiredToFailBy: scroll.panGestureRecognizer))
    }

    func testFinalStrokeMovesToPageExactlyOnceAndClearsLiveCanvas() throws {
        let pageID = UUID()
        var additions = [Mark]()
        let coordinator = NativeInkCanvas.Coordinator(pageID: pageID) { id, mark in
            XCTAssertEqual(id, pageID)
            additions.append(mark)
        }
        let canvas = PKCanvasView()
        coordinator.select(pen, on: canvas)
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        coordinator.canvasViewDidEndUsingTool(canvas)
        let native = PKDrawing(strokes: [stroke(at: .zero)])
        canvas.drawing = native
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertEqual(additions.count, 1)
        XCTAssertEqual(additions.first?.pencilDrawing?.bounds, native.bounds)
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
        // Undo in the editor removes the persisted mark. A late delegate
        // notification must never republish the cleared stroke.
        additions.removeAll()
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.finish(on: canvas)
        XCTAssertTrue(additions.isEmpty)
    }

    func testRapidStrokesSettleTogetherWithOriginalSettings() throws {
        var saved = [Mark]()
        let coordinator = NativeInkCanvas.Coordinator(pageID: UUID()) { _, mark in saved.append(mark) }
        let canvas = PKCanvasView()
        coordinator.select(pen, on: canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        let first = stroke(at: .zero)
        coordinator.canvasViewDidEndUsingTool(canvas)
        let next = NativeInkCanvas.Brush(highlighted: false, pigment: .rose, width: 7, tip: .fountain)
        coordinator.select(next, on: canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = PKDrawing(strokes: [first])
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertTrue(saved.isEmpty)
        XCTAssertEqual(canvas.drawing.strokes.count, 1)
        let second = stroke(at: CGPoint(x: 70, y: 85))
        coordinator.canvasViewDidEndUsingTool(canvas)
        canvas.drawing = PKDrawing(strokes: [first, second])
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertEqual(saved.map(\.pigment), [pen.pigment, next.pigment])
        XCTAssertEqual(saved.map(\.width), [pen.width, next.width])
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
    }

    func testCancellingTheNextStrokePublishesEarlierConfirmedInk() {
        var saved = [Mark]()
        let coordinator = NativeInkCanvas.Coordinator(pageID: UUID()) { _, mark in saved.append(mark) }
        let canvas = PKCanvasView()
        coordinator.select(pen, on: canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        let first = stroke(at: .zero)
        coordinator.canvasViewDidEndUsingTool(canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = PKDrawing(strokes: [first])
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.endUse(on: canvas, cancelled: true)
        XCTAssertEqual(saved.count, 1)
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
    }

    func testPageSwitchSavesConfirmedAndDelayedInkToTheOriginalLeaf() {
        let originalPage = UUID()
        var saved = [UUID]()
        let coordinator = NativeInkCanvas.Coordinator(pageID: originalPage) { id, _ in saved.append(id) }
        let canvas = PKCanvasView()
        coordinator.select(pen, on: canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        let first = stroke(at: .zero)
        coordinator.canvasViewDidEndUsingTool(canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        let second = stroke(at: CGPoint(x: 30, y: 50))
        canvas.drawing = PKDrawing(strokes: [first])
        coordinator.finish(on: canvas)
        XCTAssertEqual(saved, [originalPage])
        canvas.drawing = PKDrawing(strokes: [first, second])
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertEqual(saved, [originalPage, originalPage])
    }
}
#endif
