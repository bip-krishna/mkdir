import Charts
import SwiftUI

/// Swift Charts draws each continuous series separately so gaps and poles
/// match the editable ink saved with the notebook and included in PDF export.
@available(iOS 18.0, macOS 15.0, *)
struct NativePlotCurve: View {
    let plot: MathPlot
    let dark: Bool
    let scale: CGFloat

    private struct Vertex {
        let x: Double
        let y: Double
        let branch: Int
    }

    var body: some View {
        let (ink, wash) = MathPlot.curvePigments(dark: dark)
        let vertices = plot.segments.enumerated().flatMap { index, segment in
            segment.map { Vertex(x: $0.x, y: $0.y, branch: index) }
        }
        ZStack {
            trace(vertices, pigment: wash, width: 5.2)
            trace(vertices, pigment: ink, width: 2.6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func trace(_ vertices: [Vertex], pigment: Pigment, width: CGFloat) -> some View {
        Chart {
            LinePlot(vertices, x: .value(plot.function.horizontalLabel, \.x),
                     y: .value(plot.function.verticalLabel, \.y), series: .value("Branch", \.branch))
                .foregroundStyle(Color(cgColor: pigment.color))
                .lineStyle(StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXScale(domain: (plot.center.x - plot.limit)...(plot.center.x + plot.limit), range: .plotDimension(padding: 0))
        .chartYScale(domain: (plot.center.y - plot.limit)...(plot.center.y + plot.limit), range: .plotDimension(padding: 0))
    }
}
