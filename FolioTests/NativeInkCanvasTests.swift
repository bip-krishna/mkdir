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

    private func mark(at point: CGPoint) -> Mark {
        Mark(pencilStroke: stroke(at: point), pageScale: 1, pigment: .ocean, width: 3, highlighted: false)
    }

    func testLiveTailPreservesOrderingWithLegacyMarks() {
        let first = mark(at: .zero)
        let legacy = Mark(points: [.zero], pigment: .moss, width: 2, highlighted: false)
        let top = mark(at: CGPoint(x: 80, y: 70))
        var page = Leaf()
        page.ink = [first, legacy, top]
        XCTAssertEqual(NativeInkCanvas.underlay(for: page).ink?.map(\.id), [first.id, legacy.id])
        XCTAssertEqual(NativeInkCanvas.nativeTail(of: page.ink!).map(\.id), [top.id])
    }

    func testMoveUndoAndEraseUpdateLiveCanvasWithoutReportingNewInk() throws {
        let coordinator = NativeInkCanvas.Coordinator(pageID: UUID()) { _, _ in XCTFail("Replaying saved ink created a stroke") }
        let canvas = PKCanvasView()
        let original = mark(at: CGPoint(x: 12, y: 22))
        let moved = original.translated(by: CGSize(width: 30, height: 20))
        coordinator.select(pen, on: canvas)
        for mark in [original, moved, original] {
            coordinator.display([mark], on: canvas)
            coordinator.canvasViewDrawingDidChange(canvas)
            let expected = try XCTUnwrap(mark.pencilDrawing)
            XCTAssertEqual(canvas.drawing.bounds, expected.bounds)
            XCTAssertEqual(canvas.drawing.strokes.first?.transform, expected.strokes.first?.transform)
        }
        coordinator.display([], on: canvas)
        coordinator.canvasViewDrawingDidChange(canvas)
        XCTAssertTrue(canvas.drawing.strokes.isEmpty)
    }

    func testDelayedStrokeIsCommittedOnceToOriginalPageAfterUndoAndToolChange() throws {
        let pageID = UUID()
        var additions: [Mark] = []
        let coordinator = NativeInkCanvas.Coordinator(pageID: pageID) { id, mark in
            XCTAssertEqual(id, pageID)
            additions.append(mark)
        }
        let canvas = PKCanvasView()
        let earlier = mark(at: .zero)
        coordinator.select(pen, on: canvas)
        coordinator.display([earlier], on: canvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        let fresh = stroke(at: CGPoint(x: 70, y: 85))
        coordinator.canvasViewDidEndUsingTool(canvas)
        coordinator.display([], on: canvas)
        coordinator.select(.init(highlighted: true, pigment: .rose, width: 16, tip: .monoline), on: canvas)
        // PencilKit publishes the final stroke after the editor has switched tools.
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [fresh])
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.finish(on: canvas)
        XCTAssertEqual(additions.count, 1)
        let saved = try XCTUnwrap(additions.first)
        XCTAssertEqual(saved.pigment, pen.pigment)
        XCTAssertEqual(saved.width, pen.width)
        XCTAssertFalse(saved.highlighted)
        XCTAssertEqual(canvas.drawing.strokes.count, 1)
        XCTAssertEqual(canvas.drawing.bounds, saved.pencilDrawing?.bounds)
    }
}
#endif
