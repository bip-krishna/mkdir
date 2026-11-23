import SwiftUI

func pageZoom(_ value: CGFloat) -> CGFloat { min(4, max(0.4, value)) }

struct CanvasTile: Hashable, Codable {
    static let origin = Self(column: 0, row: 0)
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
