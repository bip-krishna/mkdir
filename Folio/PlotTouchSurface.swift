#if os(iOS)
import SwiftUI
import UIKit

struct PlotTouchSurface: UIViewRepresentable {
    enum Motion {
        case pinch(CGFloat, CGPoint)
        case pan(CGSize)
    }

    let canPan: Bool
    let update: (Motion?, Bool) -> Void

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.onMotion = update
        view.pan.isEnabled = canPan
    }

    final class Surface: UIView, UIGestureRecognizerDelegate {
        var onMotion: ((Motion?, Bool) -> Void)?
        private var anchor = CGPoint.zero
        private var pinching = false

        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(magnified))
        lazy var pan: UIPanGestureRecognizer = {
            let swipe = UIPanGestureRecognizer(target: self, action: #selector(panned))
            swipe.maximumNumberOfTouches = 1
            return swipe
        }()

        init() {
            super.init(frame: .zero)
            for recognizer in [pinch, pan] {
                recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
                recognizer.delegate = self
                addGestureRecognizer(recognizer)
            }
        }

        required init?(coder: NSCoder) { nil }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer === pinch || otherGestureRecognizer === pan
        }

        @objc private func magnified() {
            switch pinch.state {
            case .began:
                pinching = true
                anchor = pinch.location(in: self)
                onMotion?(.pinch(pinch.scale, anchor), false)
            case .changed:
                onMotion?(.pinch(pinch.scale, anchor), false)
            case .ended:
                onMotion?(.pinch(pinch.scale, anchor), true)
                pinching = false
            case .cancelled, .failed:
                onMotion?(nil, false)
                pinching = false
            default: break
            }
        }

        @objc private func panned() {
            guard !pinching, pinch.numberOfTouches < 2 else { return }
            let offset = pan.translation(in: self)
            let move = Motion.pan(CGSize(width: offset.x, height: offset.y))
            switch pan.state {
            case .began, .changed: onMotion?(move, false)
            case .ended: onMotion?(move, true)
            case .cancelled, .failed: onMotion?(nil, false)
            default: break
            }
        }
    }
}
#endif
