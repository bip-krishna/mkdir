import SwiftUI

extension View {
    @ViewBuilder
    func folioPencilShortcuts(tool: Binding<Tool>, pigment: Binding<Pigment>, nib: Binding<CGFloat>) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            modifier(PencilShortcuts(tool: tool, pigment: pigment, nib: nib))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
import UIKit

enum PencilPalette: String, Identifiable {
    case tools = "Pencil tools"
    case colors = "Ink color"
    case attributes = "Ink settings"

    var id: Self { self }
}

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
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @State private var previousTool: Tool?
    @State private var palette: PencilPalette?
    @State private var anchor = UnitPoint.top

    func body(content: Content) -> some View {
        content
            .background {
                PencilReceiver { preference, point in
                    switch PencilCommand(preference: preference, tool: tool, previous: previousTool) {
                    case .select(let next):
                        palette = nil
                        tool = next
                        if UIAccessibility.isVoiceOverRunning {
                            UIAccessibility.post(notification: .announcement, argument: "\(next.rawValue.capitalized) tool")
                        }
                    case .palette(let requested):
                        anchor = point
                        palette = palette == requested ? nil : requested
                    case .none:
                        break
                    }
                }
                .accessibilityHidden(true)
            }
            .onChange(of: tool) { old, _ in previousTool = old }
            .popover(item: $palette, attachmentAnchor: .point(anchor)) { kind in
                PencilPaletteView(kind: kind, tool: $tool, pigment: $pigment, nib: $nib)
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
            perform?(UIPencilInteraction.preferredTapAction, .top)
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
            guard let point, bounds.width > 0, bounds.height > 0, bounds.contains(point) else { return .top }
            return UnitPoint(x: (point.x - bounds.minX) / bounds.width, y: (point.y - bounds.minY) / bounds.height)
        }
    }
}

private struct PencilPaletteView: View {
    let kind: PencilPalette
    @Binding var tool: Tool
    @Binding var pigment: Pigment
    @Binding var nib: CGFloat
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind.rawValue)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if kind == .tools {
                HStack(spacing: 2) {
                    ForEach(Tool.allCases, id: \.self) { item in
                        Button {
                            tool = item
                            dismiss()
                        } label: {
                            Image(systemName: item.symbol)
                                .frame(width: 44, height: 44)
                                .background(item == tool ? item.selectionTint : .clear, in: Capsule())
                                .overlay {
                                    if item == tool { Capsule().strokeBorder(FolioStyle.ink, lineWidth: 1.2) }
                                }
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(item.rawValue.capitalized)
                        .accessibilityAddTraits(item == tool ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 2) {
                ForEach(Pigment.allCases, id: \.self) { item in
                    Button {
                        pigment = item
                        dismiss()
                    } label: {
                        Circle().fill(Color(cgColor: item.color))
                            .frame(width: 28, height: 28)
                            .overlay {
                                if item == pigment {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(item.rawValue.capitalized) ink")
                    .accessibilityAddTraits(item == pigment ? .isSelected : [])
                }
            }
            if kind != .colors {
                Menu {
                    Picker("Pen width", selection: $nib) {
                        ForEach(PenWidth.allCases, id: \.self) { width in
                            Text(width.label).tag(width.rawValue)
                        }
                    }
                } label: {
                    HStack {
                        Text("Pen width")
                        Spacer()
                        Text(PenWidth(rawValue: nib)?.label ?? nib.formatted())
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(FolioStyle.ink)
        .padding(16)
        .frame(width: 264)
        .presentationBackground(FolioStyle.sheet)
    }
}
#endif
