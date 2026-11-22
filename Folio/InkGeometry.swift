import CoreGraphics
import Foundation

struct InkSample {
    let location: CGPoint
    var pressure: CGFloat?

    func pagePoint(scale: CGFloat) -> CGPoint {
        CGPoint(x: location.x * scale, y: location.y * scale)
    }

    func scaled(by scale: CGFloat) -> InkSample {
        InkSample(location: pagePoint(scale: scale), pressure: pressure)
    }
}

/// A continuous centerline with one line width. PDF ink annotations support one
/// border width each, so all renderers use the same small set of pressure widths.
struct InkRun {
    let width: CGFloat
    var points: [CGPoint]
}

extension Mark {
    mutating func append(_ samples: [InkSample], scale: CGFloat) {
        for sample in samples {
            let point = sample.pagePoint(scale: scale)
            let pressure = min(1, max(0, sample.pressure ?? Self.neutralPressure))
            if point == points.last {
                // A stationary nib can press harder without moving. Preserve the
                // strongest contact for a dot, including the zero-force lift.
                if let last = pressures?.last, pressure > last {
                    pressures?[points.count - 1] = pressure
                }
                continue
            }
            if pressures == nil {
                pressures = Array(repeating: Self.neutralPressure, count: points.count)
            }
            points.append(point)
            pressures?.append(pressure)
        }
    }

    // Resting nib width for a finger, mouse, or Pencil without a force sensor.
    private static var neutralPressure: CGFloat { 0.25 }

    var inkRuns: [InkRun] {
        guard !points.isEmpty else { return [] }
        // Existing notebooks have no pressure data and retain their exact ink.
        guard let pressures, pressures.count == points.count else {
            return [InkRun(width: width, points: points)]
        }

        var runs = [InkRun]()
        var previous: InkSample?
        func emit(_ sample: InkSample) {
            defer { previous = sample }
            guard let previous, previous.location != sample.location else { return }
            let from = previous.pressure ?? Self.neutralPressure
            let to = sample.pressure ?? Self.neutralPressure
            // Vary width along sparse straight samples as well as on curves.
            let steps = highlighted ? 1 : max(1, Int(abs(nibBand(at: to) - nibBand(at: from))))
            var start = previous.location
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let center = (CGFloat(step) - 0.5) / CGFloat(steps)
                let lineWidth = highlighted ? width : nibWidth(at: from + center * (to - from))
                let end = step == steps ? sample.location : previous.interpolated(toward: sample, by: t).location
                if runs.last?.width == lineWidth {
                    runs[runs.count - 1].points.append(end)
                } else {
                    runs.append(InkRun(width: lineWidth, points: [start, end]))
                }
                start = end
            }
        }

        func sample(at index: Int) -> InkSample {
            InkSample(location: points[index], pressure: pressures[index])
        }

        emit(sample(at: 0))
        if points.count > 2 {
            for i in 1..<(points.count - 1) {
                let before = sample(at: i - 1)
                let corner = sample(at: i)
                let after = sample(at: i + 1)
                // Round a small neighborhood of each sample. Capping its extent
                // keeps sharp letter features intact even with sparse mouse input.
                let entry = corner.interpolated(toward: before, by: corner.roundingFraction(toward: before))
                let exit = corner.interpolated(toward: after, by: corner.roundingFraction(toward: after))
                let chordMidpoint = entry.interpolated(toward: exit, by: 0.5)
                if hypot(chordMidpoint.location.x - corner.location.x, chordMidpoint.location.y - corner.location.y) < 0.12 {
                    emit(corner)
                } else {
                    emit(entry)
                    // Subdivide the quadratic Bézier around the corner. Keeping
                    // real vertices here also works in PDF's polyline InkList.
                    for t: CGFloat in [0.25, 0.5, 0.75] {
                        let a = entry.interpolated(toward: corner, by: t)
                        let b = corner.interpolated(toward: exit, by: t)
                        emit(a.interpolated(toward: b, by: t))
                    }
                    emit(exit)
                }
            }
        }
        if points.count > 1 { emit(sample(at: points.count - 1)) }
        if runs.isEmpty {
            return [InkRun(width: highlighted ? width : nibWidth(at: pressures[0]), points: [points[0]])]
        }
        return runs
    }

    private func nibWidth(at pressure: CGFloat) -> CGFloat {
        width * nibBand(at: pressure) / 16
    }

    private func nibBand(at pressure: CGFloat) -> CGFloat {
        let scale = 0.55 + 0.9 * sqrt(max(0, min(1, pressure)))
        return (scale * 16).rounded()
    }
}

private extension InkSample {
    func roundingFraction(toward other: InkSample) -> CGFloat {
        let distance = hypot(other.location.x - location.x, other.location.y - location.y)
        return distance > 0 ? min(0.5, 3 / distance) : 0
    }

    func interpolated(toward other: InkSample, by t: CGFloat) -> InkSample {
        let point = CGPoint(x: location.x + t * (other.location.x - location.x),
                            y: location.y + t * (other.location.y - location.y))
        let p = pressure ?? 0.25
        return InkSample(location: point, pressure: p + t * ((other.pressure ?? 0.25) - p))
    }
}
