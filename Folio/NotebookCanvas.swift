import SwiftUI

func pageZoom(_ value: CGFloat) -> CGFloat { min(4, max(0.4, value)) }

struct CanvasTile: Hashable, Codable {
    static let origin = Self(column: 0, row: 0)
    static let paperSize = CGSize(width: 612, height: 792)
    // A sparse coordinate space. Only the tiles near the viewport get views.
    static let radius = 4096

    var column: Int
    var row: Int

    var isOnCanvas: Bool {
        (-Self.radius...Self.radius).contains(column) && (-Self.radius...Self.radius).contains(row)
    }

    func offset(in tile: CGSize) -> CGSize {
        CGSize(width: CGFloat(column + Self.radius) * tile.width,
               height: CGFloat(row + Self.radius) * tile.height)
    }

    var paperOrigin: CGPoint {
        CGPoint(x: CGFloat(column) * Self.paperSize.width, y: CGFloat(row) * Self.paperSize.height)
    }

    static func containingPaperPoint(_ point: CGPoint) -> Self {
        Self(column: max(-radius, min(radius, Int(floor(point.x / paperSize.width)))),
             row: max(-radius, min(radius, Int(floor(point.y / paperSize.height)))))
    }

    static func containing(_ point: CGPoint, tile: CGSize) -> Self {
        Self(column: max(-radius, min(radius, Int(floor(point.x / tile.width)) - radius)),
             row: max(-radius, min(radius, Int(floor(point.y / tile.height)) - radius)))
    }

    /// Legacy pages keep their reading order down the central column. Explicit
    /// positions stay stable even if new pages are appended in paged mode.
    static func positions(for pages: [Leaf]) -> [Self] {
        var used = Set(pages.compactMap(\.canvasTile).filter(\.isOnCanvas))
        var placed: Set<Self> = []
        var row = 0
        return pages.map { page in
            if let tile = page.canvasTile, tile.isOnCanvas, placed.insert(tile).inserted { return tile }
            while used.contains(Self(column: 0, row: row)) { row += 1 }
            let tile = Self(column: 0, row: row)
            used.insert(tile)
            return tile
        }
    }
}

struct CanvasWindow: Equatable {
    var minimum = CanvasTile.origin
    var maximum = CanvasTile.origin
    var focus = CanvasTile.origin

    init() {}

    init(viewport: CGRect, tile: CGSize) {
        let overscan = viewport.insetBy(dx: -tile.width * 0.25, dy: -tile.height * 0.25)
        minimum = .containing(overscan.origin, tile: tile)
        maximum = .containing(CGPoint(x: overscan.maxX, y: overscan.maxY), tile: tile)
        focus = .containing(CGPoint(x: viewport.midX, y: viewport.midY), tile: tile)
    }

    var tiles: [CanvasTile] {
        (minimum.row...maximum.row).flatMap { row in
            (minimum.column...maximum.column).map { CanvasTile(column: $0, row: row) }
        }
    }
}

struct CanvasViewport: Equatable {
    let window: CanvasWindow
    let captureBounds: CGRect

    init(visible: CGRect, tileSize: CGSize) {
        window = CanvasWindow(viewport: visible, tile: tileSize)
        let scale = tileSize.width / CanvasTile.paperSize.width
        let origin = CanvasTile.origin.offset(in: tileSize)
        // Leave room to pan before shifting the input view. Its backing texture
        // stays tied to the viewport size at every committed zoom.
        let buffer: CGFloat = 128
        let left = floor((visible.minX - origin.width) / buffer) * buffer - buffer
        let top = floor((visible.minY - origin.height) / buffer) * buffer - buffer
        captureBounds = CGRect(x: left / scale, y: top / scale,
                               width: (visible.width + 3 * buffer) / scale,
                               height: (visible.height + 3 * buffer) / scale)
    }
}

struct CanvasCapture {
    let id = UUID()
    let bounds: CGRect
}

extension Mark {
    /// Store each visible part on its paper tile, with the same ID so a stroke
    /// spanning several tiles can be undone or erased in one edit.
    func canvasParts() -> [(CanvasTile, Mark)] {
        let bounds = InkSelection.bounds(of: [self])
        guard !bounds.isNull, !bounds.isEmpty, !bounds.isInfinite else { return [] }
        let first = CanvasTile.containingPaperPoint(bounds.origin)
        let last = CanvasTile.containingPaperPoint(CGPoint(x: bounds.maxX, y: bounds.maxY))
        var parts: [(CanvasTile, Mark)] = []
        for row in first.row...last.row {
            for column in first.column...last.column {
                let tile = CanvasTile(column: column, row: row)
                let corner = tile.paperOrigin
                let region = CGRect(origin: corner, size: CanvasTile.paperSize)
                guard region.intersects(bounds), touchesCanvasTile(region) else { continue }
                parts.append((tile, translated(by: CGSize(width: -corner.x, height: -corner.y))))
            }
        }
        return parts
    }

    private func touchesCanvasTile(_ tile: CGRect) -> Bool {
        let padding = max(width, pencilDrawing?.strokes.first?.path.first.map { max($0.size.width, $0.size.height) } ?? 0)
        let target = tile.insetBy(dx: -padding, dy: -padding)
        if points.contains(where: target.contains) { return true }
        return zip(points, points.dropFirst()).contains { start, end in
            let span = CGRect(origin: start, size: .zero).union(CGRect(origin: end, size: .zero))
            return target.intersects(span.insetBy(dx: -0.01, dy: -0.01))
        }
    }
}
