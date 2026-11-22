import SwiftUI

#if os(iOS)
import UIKit

struct InkInput: UIViewRepresentable {
    var move: ([InkSample], [InkSample]) -> Void
    var finish: (Bool) -> Void

    func makeUIView(context: Context) -> TouchView { TouchView() }

    func updateUIView(_ view: TouchView, context: Context) {
        view.move = move
        view.finish = finish
    }

    final class TouchView: UIView {
        var move: (([InkSample], [InkSample]) -> Void)?
        var finish: ((Bool) -> Void)?
        private var tracking: UITouch?

        private struct PendingSample {
            var sample: InkSample
            var estimateID: NSNumber?
        }

        private var pending: [PendingSample] = []
        private var predictions: [InkSample] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            isOpaque = false
        }
        required init?(coder: NSCoder) { super.init(coder: coder) }

        private func sample(_ touch: UITouch) -> InkSample {
            let force = touch.maximumPossibleForce
            let pressure = touch.type == .pencil && force > 0 ? touch.force / force : nil
            return InkSample(location: touch.preciseLocation(in: self), pressure: pressure)
        }

        private func collect(_ touch: UITouch, event: UIEvent?, ending: Bool = false) {
            for actual in event?.coalescedTouches(for: touch) ?? [touch] {
                let estimateID = actual.estimatedPropertiesExpectingUpdates.contains(.force) ? actual.estimationUpdateIndex : nil
                pending.append(PendingSample(sample: sample(actual), estimateID: estimateID))
            }
            predictions = ending ? [] : (event?.predictedTouches(for: touch) ?? []).map(sample)
            publish(ending: ending)
        }

        private func publish(ending: Bool = false) {
            // Keep a short editable tail for Pencil's asynchronous force updates.
            // It is visible immediately, including when UIKit has only an estimate.
            let unresolved = pending.firstIndex { $0.estimateID != nil } ?? pending.count
            let count = ending ? pending.count : max(unresolved, pending.count - 32)
            let confirmed = pending.prefix(count).map(\.sample)
            pending.removeFirst(count)
            move?(confirmed, pending.map(\.sample) + predictions)
        }

        override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
            var changed = false
            for touch in touches {
                guard let id = touch.estimationUpdateIndex,
                      let index = pending.firstIndex(where: { $0.estimateID == id }) else { continue }
                pending[index].sample = sample(touch)
                if !touch.estimatedPropertiesExpectingUpdates.contains(.force) { pending[index].estimateID = nil }
                changed = true
            }
            if changed { publish() }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let pencil = touches.first(where: { $0.type == .pencil }) {
                if tracking != nil {
                    finish?(false)
                    pending.removeAll(keepingCapacity: true)
                }
                tracking = pencil
            } else if tracking == nil {
                tracking = touches.first {
                    $0.type != .direct || traitCollection.userInterfaceIdiom != .pad || !UIPencilInteraction.prefersPencilOnlyDrawing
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
            collect(tracking, event: event, ending: true)
            finish?(true)
            self.tracking = nil
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let tracking, touches.contains(tracking) else { return }
            pending.removeAll(keepingCapacity: true)
            predictions.removeAll(keepingCapacity: true)
            finish?(false)
            self.tracking = nil
        }
    }
}
#else
struct InkInput: View {
    var move: ([InkSample], [InkSample]) -> Void
    var finish: (Bool) -> Void

    var body: some View {
        Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0)
            .onChanged { move([InkSample(location: $0.location)], []) }
            .onEnded {
                move([InkSample(location: $0.location)], [])
                finish(true)
            })
    }
}
#endif
