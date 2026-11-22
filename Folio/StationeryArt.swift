import SwiftUI

/// The same four cut-paper illustrations appear on covers and in the cover picker.
struct FolioSticker: View {
    let cover: Cover

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            context.scaleBy(x: side / 100, y: side / 100)
            switch cover {
            case .fern: sprig(in: context)
            case .saffron: citrus(in: context)
            case .clay: postcard(in: context)
            case .indigo: planet(in: context)
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }

    private func outlined(_ shape: Path, _ fill: Color, in ctx: GraphicsContext, cutEdge: Bool = true) {
        if cutEdge {
            ctx.stroke(shape, with: .color(FolioStyle.sheet),
                       style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        }
        ctx.fill(shape, with: .color(fill))
        ink(shape, in: ctx)
    }

    private func ink(_ path: Path, in ctx: GraphicsContext, width: CGFloat = 1.8) {
        ctx.stroke(path, with: .color(FolioStyle.ink),
                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func sprig(in ctx: GraphicsContext) {
        var stem = Path()
        stem.move(to: CGPoint(x: 43, y: 87))
        stem.addQuadCurve(to: CGPoint(x: 56, y: 38), control: CGPoint(x: 52, y: 68))
        ctx.stroke(stem, with: .color(FolioStyle.sheet), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        ink(stem, in: ctx, width: 3)
        var leaves = Path()
        leaves.move(to: CGPoint(x: 49, y: 72))
        leaves.addQuadCurve(to: CGPoint(x: 22, y: 53), control: CGPoint(x: 27, y: 73))
        leaves.addQuadCurve(to: CGPoint(x: 49, y: 72), control: CGPoint(x: 41, y: 52))
        leaves.move(to: CGPoint(x: 51, y: 64))
        leaves.addQuadCurve(to: CGPoint(x: 79, y: 48), control: CGPoint(x: 56, y: 44))
        leaves.addQuadCurve(to: CGPoint(x: 51, y: 64), control: CGPoint(x: 74, y: 65))
        outlined(leaves, FolioStyle.mint, in: ctx)
        // Two lobes per petal give the flower its uneven, scalloped paper edge.
        var flower = Path()
        for i in 0...144 {
            let angle = Double(i) * .pi / 72
            let radius = 17.0 + 6.4 * cos(7 * angle + 0.3) + sin(3 * angle)
            let point = CGPoint(x: 55 + radius * cos(angle), y: 32 + radius * sin(angle))
            if i == 0 { flower.move(to: point) } else { flower.addLine(to: point) }
        }
        flower.closeSubpath()
        outlined(flower, FolioStyle.sheet, in: ctx)
        outlined(Path(ellipseIn: CGRect(x: 46.5, y: 23.5, width: 17, height: 17)), FolioStyle.butter, in: ctx, cutEdge: false)
        for pt in [CGPoint(x: 51, y: 31), CGPoint(x: 57, y: 28), CGPoint(x: 55, y: 35)] {
            ctx.fill(Path(ellipseIn: CGRect(origin: pt, size: CGSize(width: 1.8, height: 1.8))), with: .color(FolioStyle.ink))
        }
    }

    private func citrus(in ctx: GraphicsContext) {
        var orange = Path()
        orange.move(to: CGPoint(x: 52, y: 37))
        orange.addCurve(to: CGPoint(x: 70, y: 79), control1: CGPoint(x: 76, y: 28), control2: CGPoint(x: 89, y: 61))
        orange.addCurve(to: CGPoint(x: 26, y: 76), control1: CGPoint(x: 56, y: 94), control2: CGPoint(x: 34, y: 90))
        orange.addCurve(to: CGPoint(x: 52, y: 37), control1: CGPoint(x: 9, y: 58), control2: CGPoint(x: 27, y: 30))
        orange.closeSubpath()
        outlined(orange, FolioStyle.coral, in: ctx)
        var leaf = Path()
        leaf.move(to: CGPoint(x: 50, y: 36))
        leaf.addQuadCurve(to: CGPoint(x: 27, y: 13), control: CGPoint(x: 29, y: 37))
        leaf.addQuadCurve(to: CGPoint(x: 50, y: 36), control: CGPoint(x: 50, y: 12))
        outlined(leaf, FolioStyle.mint, in: ctx)
        var stem = Path()
        stem.move(to: CGPoint(x: 49, y: 41))
        stem.addQuadCurve(to: CGPoint(x: 62, y: 17), control: CGPoint(x: 50, y: 28))
        ink(stem, in: ctx, width: 2.8)
        var highlight = Path()
        highlight.move(to: CGPoint(x: 29, y: 58))
        highlight.addQuadCurve(to: CGPoint(x: 37, y: 46), control: CGPoint(x: 30, y: 50))
        ctx.stroke(highlight, with: .color(FolioStyle.cream), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
        for pt in [CGPoint(x: 57, y: 74), CGPoint(x: 63, y: 70), CGPoint(x: 65, y: 75)] {
            ctx.fill(Path(ellipseIn: CGRect(origin: pt, size: CGSize(width: 1.8, height: 1.8))), with: .color(FolioStyle.accent))
        }
    }

    private func postcard(in context: GraphicsContext) {
        var ctx = context
        ctx.translateBy(x: 50, y: 53)
        ctx.rotate(by: .degrees(-12))
        let card = Path(roundedRect: CGRect(x: -36, y: -24, width: 72, height: 48), cornerRadius: 3)
        outlined(card, FolioStyle.sky, in: ctx)
        var flap = Path()
        flap.move(to: CGPoint(x: -34, y: -21))
        flap.addQuadCurve(to: CGPoint(x: -2, y: 2), control: CGPoint(x: -18, y: -10))
        flap.addQuadCurve(to: CGPoint(x: 4, y: 2), control: CGPoint(x: 1, y: 5))
        flap.addLine(to: CGPoint(x: 34, y: -20))
        flap.move(to: CGPoint(x: -34, y: 21))
        flap.addLine(to: CGPoint(x: -13, y: 2))
        flap.move(to: CGPoint(x: 34, y: 21))
        flap.addLine(to: CGPoint(x: 15, y: 2))
        ink(flap, in: ctx, width: 1.5)
        var heart = Path()
        heart.move(to: CGPoint(x: 0, y: 11))
        heart.addCurve(to: CGPoint(x: -1, y: -3), control1: CGPoint(x: -18, y: 1), control2: CGPoint(x: -6, y: -12))
        heart.addCurve(to: CGPoint(x: 0, y: 11), control1: CGPoint(x: 10, y: -14), control2: CGPoint(x: 15, y: -1))
        outlined(heart, FolioStyle.coral, in: ctx, cutEdge: false)
    }

    private func planet(in ctx: GraphicsContext) {
        outlined(Path(ellipseIn: CGRect(x: 24, y: 24, width: 51, height: 52)), FolioStyle.butter, in: ctx)
        var ring = Path()
        ring.move(to: CGPoint(x: 24, y: 49))
        ring.addCurve(to: CGPoint(x: 84, y: 42), control1: CGPoint(x: -3, y: 75), control2: CGPoint(x: 64, y: 66))
        ring.addQuadCurve(to: CGPoint(x: 72, y: 43), control: CGPoint(x: 94, y: 27))
        ring.addQuadCurve(to: CGPoint(x: 74, y: 37), control: CGPoint(x: 73, y: 39))
        ring.addCurve(to: CGPoint(x: 87, y: 44), control1: CGPoint(x: 94, y: 28), control2: CGPoint(x: 94, y: 35))
        ring.addCurve(to: CGPoint(x: 24, y: 45), control1: CGPoint(x: 64, y: 78), control2: CGPoint(x: -15, y: 80))
        ring.closeSubpath()
        outlined(ring, FolioStyle.blush, in: ctx, cutEdge: false)
        var stripe = Path()
        stripe.move(to: CGPoint(x: 34, y: 44))
        stripe.addQuadCurve(to: CGPoint(x: 50, y: 32), control: CGPoint(x: 40, y: 34))
        ink(stripe, in: ctx, width: 1.4)
        for (x, y, r) in [(75.0, 19.0, 6.0), (21, 78, 4)] {
            var star = Path()
            star.move(to: CGPoint(x: x, y: y-r))
            star.addQuadCurve(to: CGPoint(x: x+r, y: y), control: CGPoint(x: x+1, y: y-1))
            star.addQuadCurve(to: CGPoint(x: x, y: y+r), control: CGPoint(x: x+1, y: y+1))
            star.addQuadCurve(to: CGPoint(x: x-r, y: y), control: CGPoint(x: x-1, y: y+1))
            star.addQuadCurve(to: CGPoint(x: x, y: y-r), control: CGPoint(x: x-1, y: y-1))
            outlined(star, FolioStyle.sheet, in: ctx, cutEdge: false)
        }
    }
}

struct CoverPattern: View {
    let cover: Cover
    var body: some View {
        Canvas { ctx, size in
            let full = CGRect(origin: .zero, size: size)
            ctx.fill(Path(full), with: .color(cover.tint))
            switch cover {
            case .fern, .clay:
                // Overlapping strips mimic two passes of ink on gingham fabric.
                let step = max(12, size.width / (cover == .fern ? 9 : 7))
                for x in stride(from: 0, to: size.width, by: step) {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: step * 0.4, height: size.height)), with: .color(.white.opacity(0.32)))
                }
                for y in stride(from: 0, to: size.height, by: step) {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: step * 0.4)), with: .color(.white.opacity(0.32)))
                }
            case .saffron:
                var rules = Path()
                for x in stride(from: -size.height, to: size.width, by: 12) {
                    rules.move(to: CGPoint(x: x, y: 0))
                    rules.addLine(to: CGPoint(x: x + size.height, y: size.height))
                }
                ctx.stroke(rules, with: .color(.white.opacity(0.45)), lineWidth: 4)
            case .indigo:
                var dots = Path()
                for row in 0..<Int(size.height / 12 + 1) {
                    for col in 0..<Int(size.width / 14 + 1) {
                        dots.addEllipse(in: CGRect(x: col * 14 + (row.isMultiple(of: 2) ? 0 : 7), y: row * 12, width: 2, height: 2))
                    }
                }
                ctx.fill(dots, with: .color(FolioStyle.sheet.opacity(0.9)))
            }
        }.accessibilityHidden(true)
    }
}
