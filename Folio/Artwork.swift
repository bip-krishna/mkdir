import SwiftUI

extension Color {
    static let parchment = Color(red: 0.972, green: 0.957, blue: 0.916)
    static let graphite = Color(red: 0.17, green: 0.18, blue: 0.15)
    static let vermilion = Color(red: 0.62, green: 0.24, blue: 0.14)
}

// A woodcut-style landscape built from contour lines in the cover's own coordinates.
struct Landscape: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let sun = CGPoint(x: w * 0.70, y: h * 0.28)
            let radius = min(w, h) * 0.125
            for index in 0..<32 {
                let angle = CGFloat(index) * .pi / 16
                var ray = Path()
                for (step, r) in [radius * 1.2, radius * (index.isMultiple(of: 3) ? 1.65 : 1.48)].enumerated() {
                    let p = CGPoint(x: sun.x + cos(angle) * r, y: sun.y + sin(angle) * r)
                    if step == 0 { ray.move(to: p) } else { ray.addLine(to: p) }
                }
                ctx.stroke(ray, with: .color(.parchment.opacity(0.8)), lineWidth: 0.9)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x-radius, y: sun.y-radius, width: radius*2, height: radius*2)), with: .color(.parchment))
            for index in 0..<32 {
                var line = Path()
                let offset = CGFloat(index) / 44
                for n in 0...120 {
                    let t = CGFloat(n) / 120
                    let ridge = 0.55 + 0.13 * sin(t * 8 + offset * 3) + 0.04 * sin(t * 17 + offset * 8)
                    let p = CGPoint(x: t*w, y: (ridge+offset)*h)
                    if n == 0 { line.move(to: p) } else { line.addLine(to: p) }
                }
                ctx.stroke(line, with: .color(.parchment.opacity(0.77)), lineWidth: index.isMultiple(of: 5) ? 1.55 : 0.8)
            }
        }.clipped().accessibilityHidden(true)
    }
}

struct BookCover: View {
    let book: Book
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Landscape().frame(height: 102)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title).font(.system(.title3, design: .serif).weight(.medium)).lineLimit(2)
                Text("\(book.pages.count) \(book.pages.count == 1 ? "page" : "pages")").font(.caption)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color.parchment).background(book.cover.tint)
        .overlay(alignment: .leading) { Rectangle().fill(.black.opacity(0.14)).frame(width: 6) }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 3)
    }
}
