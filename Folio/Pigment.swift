import CoreGraphics
import Foundation

/// Named inks keep the string identifiers used by existing notebooks. Custom ink
/// uses an opaque, 8-bit sRGB hex value in both notebook files and UserDefaults.
struct Pigment: RawRepresentable, Codable, Hashable, CaseIterable {
    let rawValue: String
    private let red: CGFloat
    private let green: CGFloat
    private let blue: CGFloat

    private init(_ name: String, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
        rawValue = name
        self.red = red
        self.green = green
        self.blue = blue
    }

    static let graphite = Self("graphite", 0.14, 0.15, 0.13)
    static let ocean = Self("ocean", 0.16, 0.31, 0.58)
    static let brick = Self("brick", 0.65, 0.24, 0.16)
    static let moss = Self("moss", 0.20, 0.41, 0.24)
    static let snow = Self("snow", 1, 1, 1)
    static let cobalt = Self("cobalt", 0.20, 0.46, 1)
    static let scarlet = Self("scarlet", 0.96, 0.18, 0.21)
    static let rose = Self("rose", 1, 0.39, 0.64)
    static let violet = Self("violet", 0.53, 0.29, 0.75)
    static let teal = Self("teal", 0.02, 0.51, 0.49)
    static let sunflower = Self("sunflower", 1, 0.79, 0.16)
    static let mint = Self("mint", 0.38, 0.88, 0.53)
    static let sky = Self("sky", 0.26, 0.75, 0.99)
    static let lilac = Self("lilac", 0.72, 0.54, 0.98)

    static let penColors: [Self] = [.graphite, .snow, .cobalt, .scarlet, .rose, .ocean, .brick, .moss, .violet, .teal]
    static let markerColors: [Self] = [.sunflower, .rose, .mint, .sky, .lilac]
    static let allCases = penColors + markerColors.filter { !penColors.contains($0) }
    var isCustom: Bool { rawValue.hasPrefix("#") }
    var label: String { isCustom ? rawValue : rawValue.capitalized }
    var color: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    init?(rawValue: String) {
        if let named = Self.allCases.first(where: { $0.rawValue == rawValue }) {
            self = named
            return
        }
        let hex = rawValue.dropFirst()
        guard rawValue.first == "#", hex.utf8.count == 6,
              hex.allSatisfy(\.isHexDigit), let rgb = UInt32(hex, radix: 16) else { return nil }
        self.init(rgb: rgb)
    }

    private init(rgb: UInt32) {
        self.init(String(format: "#%06X", rgb),
                  CGFloat((rgb >> 16) & 255) / 255,
                  CGFloat((rgb >> 8) & 255) / 255,
                  CGFloat(rgb & 255) / 255)
    }

    init?(customColor: CGColor) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let sample = customColor.converted(to: space, intent: .relativeColorimetric, options: nil),
              let components = sample.components, components.count == 4 else { return nil }
        func byte(_ component: CGFloat) -> UInt32 {
            UInt32((min(1, max(0, component)) * 255).rounded())
        }
        self.init(rgb: byte(components[0]) << 16 | byte(components[1]) << 8 | byte(components[2]))
    }
}
