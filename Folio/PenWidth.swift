import CoreGraphics

enum PenWidth: CGFloat, CaseIterable {
    case fine = 1.3
    case medium = 2.5
    case broad = 5

    var label: String {
        switch self {
        case .fine: "Fine"
        case .medium: "Medium"
        case .broad: "Broad"
        }
    }
}
