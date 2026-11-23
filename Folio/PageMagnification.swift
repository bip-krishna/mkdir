import SwiftUI

/// A pinch previews the page as a transform and changes its layout once, on release.
struct PagePinch {
    let zoom: CGFloat
    let anchor: CGPoint
    let contentSize: CGSize
    let symmetric: Bool

    func preview(factor: CGFloat, target: CGPoint) -> CGAffineTransform {
        CGAffineTransform(a: factor, b: 0, c: 0, d: factor,
                          tx: target.x - anchor.x * factor, ty: target.y - anchor.y * factor)
    }

    func offset(in size: CGSize, screenAnchor: CGPoint, zoom targetZoom: CGFloat) -> CGPoint {
        let factor = targetZoom / zoom
        let horizontal = symmetric
            ? anchor.x * size.width / max(1, contentSize.width)
            : size.width / 2 + (anchor.x - contentSize.width / 2) * factor
        let vertical = anchor.y * size.height / max(1, contentSize.height)
        return CGPoint(x: horizontal - screenAnchor.x, y: vertical - screenAnchor.y)
    }
}

@MainActor @Observable
final class PageZoomPreview {
    var transform = CGAffineTransform.identity
}

struct PageZoomEffect: ViewModifier {
    let preview: PageZoomPreview

    func body(content: Content) -> some View {
        let transform = preview.transform
        content
            .scaleEffect(transform.a, anchor: .topLeading)
            .offset(x: transform.tx, y: transform.ty)
    }
}


struct CanvasJump {
    let id = UUID()
    let point: CGPoint
}

struct NotebookScrollAnchor: ViewModifier {
    let canvas: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, macOS 15.0, *) {
            content.defaultScrollAnchor(canvas ? .center : .topLeading, for: .initialOffset)
        } else {
            content.defaultScrollAnchor(canvas ? .center : .topLeading)
        }
    }
}
