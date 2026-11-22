import SwiftUI

extension Color {
    static let parchment = Color(red: 0.972, green: 0.957, blue: 0.916)
    static let graphite = Color(red: 0.17, green: 0.18, blue: 0.15)
    static let vermilion = Color(red: 0.62, green: 0.24, blue: 0.14)
}

struct BookCover: View {
    let book: Book
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                Color.clear.aspectRatio(1.85, contentMode: .fit)
                    .overlay {
                        ZStack {
                            FolioSticker(cover: book.cover).padding(.top, 5)
                            CoverAccents().foregroundStyle(FolioStyle.ink.opacity(0.65))
                        }.padding(.leading, 8)
                    }
                Text(book.title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background { FolioTape().fill(FolioStyle.sheet) }
                    .padding(.leading, 9).padding(.trailing, 3).padding(.bottom, 11)
            }
            .padding(.leading, 7).padding(.trailing, 3)
            .frame(maxWidth: .infinity)
            .background { CoverPattern(cover: book.cover) }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(FolioStyle.ink.opacity(0.30), lineWidth: 0.9) }
            .background {
                RoundedRectangle(cornerRadius: 9).fill(FolioStyle.sheet)
                    .overlay { RoundedRectangle(cornerRadius: 9).stroke(FolioStyle.line) }
                    .offset(x: 1, y: 3)
            }
            .overlay(alignment: .leading) { NotebookRings().frame(width: 17).offset(x: -3) }
            .shadow(color: FolioStyle.ink.opacity(0.08), radius: 2, x: 1, y: 4)
            HStack(spacing: 4) {
                Image(systemName: book.link != nil ? "link" : "doc.on.doc").imageScale(.small)
                Text("\(book.pages.count) \(book.pages.count == 1 ? "page" : "pages")")
            }.font(.caption).foregroundStyle(FolioStyle.muted).padding(.leading, 4)
        }.foregroundStyle(FolioStyle.ink)
    }
}

private struct NotebookRings: View {
    var body: some View {
        Canvas { ctx, size in
            let count = max(3, Int(size.height / 21))
            for i in 0..<count {
                let y = 10 + (size.height - 20) * (CGFloat(i) + 0.5) / CGFloat(count)
                let hole = Path(ellipseIn: CGRect(x: 9, y: y - 2.6, width: 5, height: 5.2))
                ctx.fill(hole, with: .color(FolioStyle.ink))
                var loop = Path()
                loop.move(to: CGPoint(x: 11.5, y: y))
                loop.addCurve(to: CGPoint(x: 4.8, y: y + 5),
                              control1: CGPoint(x: -2.8, y: y - 5.5), control2: CGPoint(x: -1.8, y: y + 5))
                ctx.stroke(loop, with: .color(FolioStyle.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                ctx.stroke(loop, with: .color(FolioStyle.sheet.opacity(0.78)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            }
        }.accessibilityHidden(true)
    }
}

private struct CoverAccents: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (x, y, r) in [(0.24, 0.63, 3.0), (0.78, 0.34, 4.0)] {
            let cx = rect.width*x, cy = rect.height*y
            path.move(to: CGPoint(x: cx, y: cy-r))
            path.addQuadCurve(to: CGPoint(x: cx+r, y: cy), control: CGPoint(x: cx+0.5, y: cy-0.5))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy+r), control: CGPoint(x: cx+0.5, y: cy+0.5))
            path.addQuadCurve(to: CGPoint(x: cx-r, y: cy), control: CGPoint(x: cx-0.5, y: cy+0.5))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy-r), control: CGPoint(x: cx-0.5, y: cy-0.5))
        }
        return path
    }
}
