import PencilKit

extension Mark {
    init(pencilStroke: PKStroke, pageScale: CGFloat, pigment: Pigment, width: CGFloat, highlighted: Bool) {
        let drawing = PKDrawing(strokes: [pencilStroke])
        let scale = CGAffineTransform(scaleX: pageScale, y: pageScale)
        let pageDrawing = pageScale == 1 ? drawing : drawing.transformed(using: scale)
        let transform = pencilStroke.transform.concatenating(scale)
        let path = pencilStroke.path
        // Keep an ordinary PDF InkList and a centerline for hit testing. The original
        // PencilKit spline, tip shape, tilt and texture are all in the drawing.
        let samples = path.interpolatedPoints(by: .parametricStep(0.5))
        var points = samples.map { $0.location.applying(transform) }
        if let end = path.last?.location.applying(transform), points.last != end {
            points.append(end)
        }
        self.init(points: points, pigment: pigment, width: width, highlighted: highlighted, pencilDrawing: pageDrawing)
    }
}

extension PKStroke {
    func hits(_ samples: [CGPoint], tolerance: CGFloat) -> Bool {
        let bounds = renderBounds.insetBy(dx: -tolerance, dy: -tolerance)
        let candidates = samples.filter { bounds.contains($0) }
        guard !candidates.isEmpty, let first = path.first else { return false }
        let scale = max(hypot(transform.a, transform.b), hypot(transform.c, transform.d))
        func footprint(_ point: PKStrokePoint) -> (center: CGPoint, radius: CGFloat) {
            (point.location.applying(transform), tolerance + scale * max(point.size.width, point.size.height) / 2)
        }
        var start = footprint(first)
        for point in path.interpolatedPoints(by: .parametricStep(0.5)) {
            let end = footprint(point)
            if Mark.hitsSegment(from: start.center, to: end.center, radii: (start.radius, end.radius), samples: candidates) {
                return true
            }
            start = end
        }
        let end = footprint(path[path.count - 1])
        return Mark.hitsSegment(from: start.center, to: end.center, radii: (start.radius, end.radius), samples: candidates)
    }
}

enum PencilArtwork {
    // The SwiftUI context can report a viewport-sized clip at the page origin
    // even when zoom has moved the viewport elsewhere. Its callers pass page bounds.
    // Tile large drawings to bound the size of each PencilKit bitmap.
    static func draw(_ drawing: PKDrawing, in ctx: CGContext, scale requestedScale: CGFloat? = nil, within bounds: CGRect? = nil) {
        let rect = drawing.bounds.intersection(bounds ?? ctx.boundingBoxOfClipPath).integral
        guard !rect.isNull, !rect.isEmpty, !rect.isInfinite else { return }
        let scale = min(8, max(0.25, requestedScale ?? hypot(ctx.ctm.a, ctx.ctm.b)))
        let side = max(1, floor(1536 / scale))
        for y in stride(from: rect.minY, to: rect.maxY, by: side) {
            for x in stride(from: rect.minX, to: rect.maxX, by: side) {
                let tile = CGRect(x: x, y: y, width: min(side, rect.maxX - x), height: min(side, rect.maxY - y))
                autoreleasepool {
                    var bitmap: CGImage?
                    #if os(macOS)
                    NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                        let image = drawing.image(from: tile, scale: scale)
                        bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                    }
                    #else
                    UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                        bitmap = drawing.image(from: tile, scale: scale).cgImage
                    }
                    #endif
                    guard let bitmap else { return }
                    ctx.saveGState()
                    ctx.translateBy(x: tile.minX, y: tile.maxY)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(bitmap, in: CGRect(origin: .zero, size: tile.size))
                    ctx.restoreGState()
                }
            }
        }
    }
}
