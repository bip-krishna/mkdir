import SwiftUI

extension View {
    @ViewBuilder
    func folioPencilShortcuts(request: Binding<PencilPaletteRequest?>, tool: Binding<Tool>, pigment: Binding<Pigment>,
                              nib: Binding<CGFloat>, penTip: Binding<InkPenTip>) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            modifier(PencilShortcuts(request: request, tool: tool, pigment: pigment, nib: nib, penTip: penTip))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct PencilPaletteRequest {
    let kind: PencilPalette
    let anchor: UnitPoint
}

enum PencilPalette: String, Identifiable {
    case tools = "Pencil tools"
    case colors = "Ink color"
    case attributes = "Ink settings"

    var id: Self { self }
}

#if os(iOS)
import UIKit

enum PencilCommand: Equatable {
    case select(Tool)
    case palette(PencilPalette)
    case none

    init(preference: UIPencilPreferredAction, tool: Tool, previous: Tool?) {
        switch preference {
        case .switchEraser:
            self = .select(tool == .erase ? previous ?? .pen : .erase)
        case .switchPrevious:
            self = previous.map(Self.select) ?? .none
        case .showColorPalette:
            self = .palette(.colors)
        case .showInkAttributes:
            self = .palette(.attributes)
        case .showContextualPalette:
            self = .palette(.tools)
        default:
            // Includes disabled gestures, system-owned shortcuts and future actions.
            self = .none
        }
    }
}

private struct PencilShortcuts: ViewModifier {
    @Binding var request: PencilPaletteRequest?
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @Binding var penTip: InkPenTip
    @State private var previousTool: Tool?
    private var anchor: UnitPoint { request?.anchor ?? .center }

    private var inspector: Binding<PencilPalette?> {
        Binding(get: { request?.kind == .tools ? nil : request?.kind }, set: { value in
            if value == nil, request?.kind != .tools { request = nil }
        })
    }

    private func toggle(_ requested: PencilPalette, at point: UnitPoint) {
        request = request?.kind == requested ? nil : PencilPaletteRequest(kind: requested, anchor: point)
    }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(request?.kind == .tools)
            .background {
                PencilReceiver { preference, point in
                    switch PencilCommand(preference: preference, tool: tool, previous: previousTool) {
                    case .select(let next):
                        request = nil
                        tool = next
                        if UIAccessibility.isVoiceOverRunning {
                            UIAccessibility.post(notification: .announcement, argument: "\(next.rawValue.capitalized) tool")
                        }
                    case .palette(let requested):
                        toggle(requested, at: point)
                    case .none:
                        break
                    }
                }
                .accessibilityHidden(true)
            }
            .onChange(of: tool) { old, _ in previousTool = old }
            .overlay {
                if request?.kind == .tools {
                    PencilToolWheel(tool: $tool, pigment: $pigment, nib: $nib, penTip: penTip,
                                    anchor: anchor, inspect: { request = PencilPaletteRequest(kind: $0, anchor: anchor) },
                                    close: { request = nil })
                }
            }
            .popover(item: inspector, attachmentAnchor: .point(anchor)) { kind in
                PencilPaletteView(kind: kind, tool: $tool, pigment: $pigment, nib: $nib, penTip: $penTip)
                    .presentationCompactAdaptation(.popover)
            }
    }
}

/// A passive surface in the editor's visible view hierarchy. Both the legacy
/// double-tap callback and Pencil Pro events feed the same preference handler.
private struct PencilReceiver: UIViewRepresentable {
    var perform: (UIPencilPreferredAction, UnitPoint) -> Void

    func makeUIView(context: Context) -> ReceiverView { ReceiverView() }

    func updateUIView(_ view: ReceiverView, context: Context) {
        view.perform = perform
    }

    final class ReceiverView: UIView, UIPencilInteractionDelegate {
        var perform: ((UIPencilPreferredAction, UnitPoint) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let interaction = UIPencilInteraction()
            interaction.delegate = self
            addInteraction(interaction)
        }

        required init?(coder: NSCoder) { nil }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            perform?(UIPencilInteraction.preferredTapAction, .center)
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            perform?(UIPencilInteraction.preferredTapAction, anchor(for: tap.hoverPose?.location))
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended else { return }
            perform?(UIPencilInteraction.preferredSqueezeAction, anchor(for: squeeze.hoverPose?.location))
        }

        private func anchor(for point: CGPoint?) -> UnitPoint {
            guard let point, bounds.width > 0, bounds.height > 0, bounds.contains(point) else { return .center }
            return UnitPoint(x: (point.x - bounds.minX) / bounds.width, y: (point.y - bounds.minY) / bounds.height)
        }
    }
}

private struct PencilPaletteView: View {
    let kind: PencilPalette
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @Binding var penTip: InkPenTip
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let brush = tool.isInkTool ? tool : .pen
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(kind == .attributes ? brush.brushName + " options" : kind.rawValue)
                    .font(FolioStyle.display(22))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.foregroundStyle(FolioStyle.accent)
            }
            InkInspector(tool: brush, pigment: $pigment, nib: $nib, penTip: $penTip,
                         colorsOnly: kind == .colors, pickedColor: {
                if kind == .colors { dismiss() }
            })
        }
        .font(.system(.subheadline, design: .rounded))
        .buttonStyle(.plain)
        .foregroundStyle(FolioStyle.ink)
        .padding(16)
        .frame(idealWidth: 340, maxWidth: 420)
        .presentationBackground(FolioStyle.sheet)
    }

}
#endif
