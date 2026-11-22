import SwiftUI

#if os(iOS)
import UIKit

struct InkInput: UIViewRepresentable {
    var move: ([CGPoint]) -> Void
    var finish: (Bool) -> Void

    func makeUIView(context: Context) -> TouchView { TouchView() }
    func updateUIView(_ view: TouchView, context: Context) {
        view.move = move
        view.finish = finish
    }

    final class TouchView: UIView {
        var move: (([CGPoint]) -> Void)?
        var finish: ((Bool) -> Void)?
        private var tracking: UITouch?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            isOpaque = false
        }
        required init?(coder: NSCoder) { super.init(coder: coder) }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let pencil = touches.first(where: { $0.type == .pencil }) {
                if tracking != nil { finish?(false) }
                tracking = pencil
            } else if tracking == nil { tracking = touches.first }
            guard let tracking, touches.contains(tracking) else { return }
            move?([tracking.location(in: self)])
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            move?((event?.coalescedTouches(for: tracking) ?? [tracking]).map { $0.location(in: self) })
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            move?([tracking.location(in: self)])
            finish?(true)
            self.tracking = nil
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            finish?(false)
            self.tracking = nil
        }
    }
}
#else
struct InkInput: View {
    var move: ([CGPoint]) -> Void
    var finish: (Bool) -> Void
    var body: some View {
        Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0)
            .onChanged { move([$0.location]) }.onEnded { _ in finish(true) })
    }
}
#endif
