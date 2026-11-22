import SwiftUI
import CoreText

enum FolioStyle {
    static let cream = color(0xFFF8F0)
    static let sheet = color(0xFFFCF8)
    static let ink = color(0x323044)
    static let muted = color(0x696071)
    static let blush = color(0xF7C6D9)
    static let butter = color(0xFFE59A)
    static let mint = color(0xCDECCF)
    static let sky = color(0xBFDFFF)
    static let lavender = color(0xD9C8F2)
    static let coral = color(0xFF8F7A)
    // Dark enough for text and focus indicators on pale paper.
    static let accent = color(0x903B4B)
    static let line = color(0xD8CCD0)

    private static func color(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double(rgb >> 16) / 255,
              green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    private static let lettering = "BradleyHandITCTT-Bold"
    private static let hasLettering = CTFontCopyPostScriptName(
        CTFontCreateWithName(lettering as CFString, 24, nil)) as String == lettering

    static func display(_ size: CGFloat) -> Font {
        if hasLettering { return .custom(lettering, size: size, relativeTo: .title2) }
        return .system(size: size, weight: .bold, design: .rounded)
    }
}

extension Cover {
    var tint: Color {
        switch self {
        case .fern: FolioStyle.mint
        case .saffron: FolioStyle.butter
        case .clay: FolioStyle.blush
        case .indigo: FolioStyle.lavender
        }
    }

    var label: String {
        switch self {
        case .fern: "Fern"
        case .saffron: "Citrus"
        case .clay: "Postcard"
        case .indigo: "Night sky"
        }
    }
}

struct FolioTape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, tooth = min(h * 0.13, w * 0.035, 4)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tooth, y: rect.minY + 1))
        path.addLine(to: CGPoint(x: rect.maxX - tooth, y: rect.minY))
        for step in 1...6 {
            path.addLine(to: CGPoint(x: rect.maxX - (step.isMultiple(of: 2) ? tooth : 0),
                                     y: rect.minY + h * CGFloat(step) / 6))
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - 1))
        for step in 1...5 {
            path.addLine(to: CGPoint(x: rect.minX + (step.isMultiple(of: 2) ? 0 : tooth),
                                     y: rect.maxY - h * CGFloat(step) / 6))
        }
        path.closeSubpath()
        return path
    }
}

struct FolioGrid: View {
    var spacing: CGFloat = 16
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: spacing, to: size.width, by: spacing) {
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: spacing, to: size.height, by: spacing) {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(FolioStyle.ink.opacity(0.065)), lineWidth: 0.7)
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
