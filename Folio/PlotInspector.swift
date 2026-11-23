import SwiftUI

enum PlotScale {
    static let levels: [Double] = [0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000]

    static func nearest(_ value: Double) -> Double {
        levels.min { abs(log($0 / value)) < abs(log($1 / value)) } ?? 10
    }
}

struct InspectedPlot: Identifiable {
    let id: UUID
    let pageID: UUID
    let revision: UUID
    let function: MathFunction
    let limit: Double
    let center: CGPoint
    let dark: Bool
}

struct PlotInspector: View {
    let snapshot: InspectedPlot
    let save: (Double, CGPoint) -> Bool
    @State private var limit: Double
    @State private var center: CGPoint
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(snapshot: InspectedPlot, save: @escaping (Double, CGPoint) -> Bool) {
        self.snapshot = snapshot
        self.save = save
        _limit = State(initialValue: snapshot.limit)
        _center = State(initialValue: snapshot.center)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Done") {
                    if save(limit, center) { dismiss() } else { failed = true }
                }
                .buttonStyle(.borderedProminent).tint(FolioStyle.accent).foregroundStyle(.white)
                .accessibilityIdentifier("savePlotZoom")
            }
            Text(snapshot.function.displayTitle)
                .font(FolioStyle.display(29))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22).padding(.vertical, 6)
                .background { FolioTape().fill(FolioStyle.mint) }
            PlotPaper(function: snapshot.function, dark: snapshot.dark, limit: $limit, center: $center)
            if failed {
                Text("The graph changed or there is too little room. Reopen it to try again.")
                    .foregroundStyle(FolioStyle.accent).font(.caption)
            }
        }
        .padding(22)
        .frame(maxWidth: 580)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
        .frame(minWidth: 370, idealWidth: 490, minHeight: 420, idealHeight: 520)
        #endif
        .background(FolioStyle.cream)
        .foregroundStyle(FolioStyle.ink)
        .presentationDetents([.large])
    }
}

extension MathFunction {
    var displayTitle: String {
        title.replacingOccurrences(of: #"\^2(?![0-9.])"#, with: "²", options: .regularExpression)
            .replacingOccurrences(of: #"\^3(?![0-9.])"#, with: "³", options: .regularExpression)
            .replacingOccurrences(of: "*", with: " · ")
            .replacingOccurrences(of: "-", with: "−")
    }
}

struct PlotPaper: View {
    let function: MathFunction
    let dark: Bool
    @Binding var limit: Double
    var center: Binding<CGPoint>?
    @State private var pinchStart: Double?
    @State private var panStart: CGPoint?

    private var drawsNativeCurve: Bool {
        if #available(iOS 18.0, macOS 15.0, *) { return true }
        return false
    }

    var body: some View {
        let focus = center?.wrappedValue ?? .zero
        let plot = MathPlot(function: function, limit: limit, center: focus)
        let side: CGFloat = 240
        let strokes = plot.strokes(side: side, dark: dark, includeCurve: !drawsNativeCurve)
        let bounds = MathInkRow.bounds(of: strokes).insetBy(dx: -12, dy: -12)
        VStack(spacing: 12) {
            GeometryReader { area in
                let scale = min(area.size.width / bounds.width, area.size.height / bounds.height)
                let graphWidth = (side - 2 * MathPlot.paperInset) * scale
                Canvas { context, size in
                    context.translateBy(x: (size.width - bounds.width * scale) / 2,
                                        y: (size.height - bounds.height * scale) / 2)
                    context.scaleBy(x: scale, y: scale)
                    context.translateBy(x: -bounds.minX, y: -bounds.minY)
                    context.withCGContext { cg in
                        for stroke in strokes { Paper.draw(stroke, in: cg, onDarkPaper: dark) }
                    }
                }
                .overlay {
                    if #available(iOS 18.0, macOS 15.0, *), graphWidth > 0, !plot.segments.isEmpty {
                        NativePlotCurve(plot: plot, dark: dark, scale: scale)
                            .frame(width: graphWidth, height: graphWidth)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture().onChanged { drag in
                    guard let center else { return }
                    let start = panStart ?? center.wrappedValue
                    panStart = start
                    let pointsPerUnit = graphWidth / (2 * limit)
                    guard pointsPerUnit > 0 else { return }
                    center.wrappedValue = CGPoint(x: min(100_000, max(-100_000, start.x - drag.translation.width / pointsPerUnit)),
                                                  y: min(100_000, max(-100_000, start.y + drag.translation.height / pointsPerUnit)))
                }.onEnded { _ in panStart = nil }, including: center == nil ? .none : .gesture)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background(dark ? FolioStyle.ink : FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FolioStyle.line) }
            .contentShape(Rectangle())
            .gesture(MagnificationGesture().onChanged { value in
                let initial = pinchStart ?? limit
                pinchStart = initial
                limit = PlotScale.nearest(initial / Double(value))
            }.onEnded { _ in pinchStart = nil })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Graph of " + function.displayTitle)
            .accessibilityIdentifier("plotInspectorGraph")
            .accessibilityValue("Center " + MathCalculation.format(focus.x) + ", " + MathCalculation.format(focus.y))
            if plot.segments.isEmpty {
                Text("Curve outside this range").font(.caption)
            }
            HStack(spacing: 10) {
                zoomButton("minus", label: "Zoom out", value: PlotScale.levels.first { $0 > limit })
                Text("±" + MathCalculation.format(limit))
                    .font(FolioStyle.display(21)).frame(minWidth: 56)
                    .accessibilityLabel("Axis range ±" + MathCalculation.format(limit))
                    .accessibilityIdentifier("plotRange")
                zoomButton("plus", label: "Zoom in", value: PlotScale.levels.last { $0 < limit })
                if let center {
                    Button { center.wrappedValue = .zero } label: {
                        Image(systemName: "scope").font(.headline).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Center graph")
                }
            }
            .padding(.horizontal, 6)
            .background(FolioStyle.lavender.opacity(0.6), in: Capsule())
        }
    }

    private func zoomButton(_ icon: String, label: String, value: Double?) -> some View {
        Button { if let value { limit = value } } label: {
            Image(systemName: icon).font(.headline).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain).disabled(value == nil).accessibilityLabel(label)
    }
}
