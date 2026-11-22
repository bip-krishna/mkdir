import SwiftUI

#if os(iOS)
import UIKit

struct InkInput: UIViewRepresentable {
    let pencilOnly: Bool
    var move: ([InkSample]) -> Void
    var finish: (Bool) -> Void

    func makeUIView(context: Context) -> TouchView { TouchView() }

    func updateUIView(_ view: TouchView, context: Context) {
        view.pencilOnly = pencilOnly
        view.move = move
        view.finish = finish
    }

    final class TouchView: UIView {
        var move: (([InkSample]) -> Void)?
        var finish: ((Bool) -> Void)?
        var pencilOnly = false
        private var tracking: UITouch?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            isOpaque = false
        }
        required init?(coder: NSCoder) { super.init(coder: coder) }

        private func collect(_ touch: UITouch, event: UIEvent?) {
            let actual = event?.coalescedTouches(for: touch) ?? [touch]
            move?(actual.map { InkSample(location: $0.preciseLocation(in: self)) })
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let pencil = touches.first(where: { $0.type == .pencil }) {
                if tracking != nil {
                    finish?(false)
                }
                tracking = pencil
            } else if tracking == nil {
                tracking = touches.first {
                    !pencilOnly || $0.type != .direct
                }
            }
            guard let tracking, touches.contains(tracking) else { return }
            collect(tracking, event: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            collect(tracking, event: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            collect(tracking, event: event)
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
    let pencilOnly: Bool
    var move: ([InkSample]) -> Void
    var finish: (Bool) -> Void

    var body: some View {
        Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0)
            .onChanged { move([InkSample(location: $0.location)]) }
            .onEnded {
                move([InkSample(location: $0.location)])
                finish(true)
            })
    }
}
#endif
