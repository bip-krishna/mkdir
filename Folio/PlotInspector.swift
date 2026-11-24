import SwiftUI

enum PlotScale {
    static let bounds = 0.25...1000.0
    static let levels: [Double] = [0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000]

    static func bounded(_ value: Double) -> Double {
        min(bounds.upperBound, max(bounds.lowerBound, value))
    }

    static func step(from value: Double, closer: Bool) -> Double? {
        let next = bounded(closer ? value / 1.25 : value * 1.25)
        return next == value ? nil : next
    }
}

struct PlotViewport: Equatable {
    var limit: Double
    var center: CGPoint

    func magnified(by factor: CGFloat, at anchor: CGPoint) -> Self {
        let next = PlotScale.bounded(limit / max(0.001, factor))
        let difference = limit - next
        return Self(limit: next, center: CGPoint(x: center.x + anchor.x * difference,
                                                  y: center.y + anchor.y * difference))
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
    var body: some View {
        VStack(spacing: 12) {
            preview
            controls
        }
    }

    private var preview: some View {
        let focus = center?.wrappedValue ?? .zero
        let centerLabel = "Center " + MathCalculation.format(focus.x) + ", " + MathCalculation.format(focus.y)
        return PlotViewportSurface(function: function, dark: dark, limit: $limit, center: center)
            .aspectRatio(1, contentMode: .fit)
            .background(dark ? FolioStyle.ink : FolioStyle.sheet, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(FolioStyle.line).allowsHitTesting(false) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Graph of " + function.displayTitle)
            .accessibilityIdentifier("plotInspectorGraph")
            .accessibilityValue(centerLabel)
            .frame(maxWidth: .infinity)
    }

    private var controls: some View {
        let display = limit.formatted(FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.significantDigits(1...4)))
        return HStack(spacing: 10) {
            zoomButton("minus", label: "Zoom out", value: PlotScale.step(from: limit, closer: false))
            Text("±" + display)
                .font(FolioStyle.display(21)).monospacedDigit().frame(minWidth: 74)
                .accessibilityLabel("Axis range ±" + MathCalculation.format(limit))
                .accessibilityIdentifier("plotRange")
            zoomButton("plus", label: "Zoom in", value: PlotScale.step(from: limit, closer: true))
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

    private func zoomButton(_ icon: String, label: String, value: Double?) -> some View {
        Button { if let value { limit = value } } label: {
            Image(systemName: icon).font(.headline).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain).disabled(value == nil).accessibilityLabel(label)
    }
}

private struct PlotViewportSurface: View {
    let function: MathFunction
    let dark: Bool
    @Binding var limit: Double
    let center: Binding<CGPoint>?
    #if os(iOS)
    @State private var touchedViewport: PlotViewport?
    #else
    @GestureState private var magnification: MagnifyGesture.Value?
    @GestureState private var pan: CGSize?
    #endif

    var body: some View {
        GeometryReader { geometry in
            surface(in: geometry.size)
        }
    }

    @ViewBuilder private func surface(in size: CGSize) -> some View {
        let scale = min(size.width, size.height) / 264
        let graphWidth = (240 - 2 * MathPlot.paperInset) * scale
        let saved = PlotViewport(limit: limit, center: center?.wrappedValue ?? .zero)
        #if os(iOS)
        plotInk(touchedViewport ?? saved, scale: scale, graphWidth: graphWidth, moving: touchedViewport != nil)
            .overlay {
                PlotTouchSurface(canPan: center != nil) { motion, finished in
                    let next: PlotViewport?
                    switch motion {
                    case .pinch(let factor, let location):
                        let unit = UnitPoint(x: location.x / max(1, size.width), y: location.y / max(1, size.height))
                        let anchor = center == nil ? .zero : plotAnchor(unit, in: size, graphWidth: graphWidth)
                        next = saved.magnified(by: factor, at: anchor)
                    case .pan(let distance):
                        next = panned(saved, by: distance, graphWidth: graphWidth)
                    case nil: next = nil
                    }
                    if let next, finished { save(next) }
                    touchedViewport = finished ? nil : next
                }
                .accessibilityHidden(true)
            }
        #else
        let view = viewport(saved, size: size, graphWidth: graphWidth)
        let pinch = pinchGesture(saved, size: size, graphWidth: graphWidth)
        let drag = panGesture(saved, graphWidth: graphWidth)
        let mode: GestureMask = center == nil ? .none : .gesture
        plotInk(view, scale: scale, graphWidth: graphWidth, moving: magnification != nil || pan != nil)
            .contentShape(Rectangle())
            .gesture(pinch)
            .simultaneousGesture(drag, including: mode)
        #endif
    }

    private func plotInk(_ view: PlotViewport, scale: CGFloat, graphWidth: CGFloat, moving: Bool) -> some View {
        let plot = MathPlot(function: function, limit: view.limit, center: view.center)
        let native = drawsNativeCurve && !moving
        let strokes = plot.strokes(side: 240, dark: dark, includeCurve: !native)
        return Canvas { context, size in
            context.translateBy(x: (size.width - 240 * scale) / 2, y: (size.height - 240 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.withCGContext { cg in
                for stroke in strokes { Paper.draw(stroke, in: cg, onDarkPaper: dark) }
            }
        }
        .overlay {
            if #available(iOS 18.0, macOS 15.0, *), native, graphWidth > 0, !plot.segments.isEmpty {
                NativePlotCurve(plot: plot, dark: dark, scale: scale)
                    .frame(width: graphWidth, height: graphWidth)
            }
        }
        .overlay(alignment: .bottom) {
            if plot.segments.isEmpty {
                Text("Curve outside this range").font(.caption)
                    .padding(4)
                    .background(FolioStyle.cream, in: Capsule())
                    .foregroundStyle(FolioStyle.muted)
                    .padding(.bottom, 6)
                    .allowsHitTesting(false)
            }
        }
    }

    private var drawsNativeCurve: Bool {
        if #available(iOS 18.0, macOS 15.0, *) { return true }
        return false
    }

    #if os(macOS)
    private func pinchGesture(_ saved: PlotViewport, size: CGSize, graphWidth: CGFloat) -> some Gesture {
        MagnifyGesture()
            .updating($magnification) { value, state, transaction in
                transaction.animation = nil
                state = value
            }
            .onEnded { gesture in
                let anchor = center == nil ? .zero : plotAnchor(gesture.startAnchor, in: size, graphWidth: graphWidth)
                save(saved.magnified(by: gesture.magnification, at: anchor))
            }
    }

    private func panGesture(_ saved: PlotViewport, graphWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($pan) { value, state, transaction in
                transaction.animation = nil
                state = value.translation
            }
            .onEnded { drag in
                guard magnification == nil else { return }
                save(panned(saved, by: drag.translation, graphWidth: graphWidth))
            }
    }

    private func viewport(_ saved: PlotViewport, size: CGSize, graphWidth: CGFloat) -> PlotViewport {
        if let magnification {
            let anchor = center == nil ? .zero : plotAnchor(magnification.startAnchor, in: size, graphWidth: graphWidth)
            return saved.magnified(by: magnification.magnification, at: anchor)
        }
        return pan.map { panned(saved, by: $0, graphWidth: graphWidth) } ?? saved
    }

    #endif

    private func plotAnchor(_ point: UnitPoint, in size: CGSize, graphWidth: CGFloat) -> CGPoint {
        guard graphWidth > 0 else { return .zero }
        return CGPoint(x: min(1, max(-1, (point.x - 0.5) * 2 * size.width / graphWidth)),
                       y: min(1, max(-1, (0.5 - point.y) * 2 * size.height / graphWidth)))
    }

    private func panned(_ view: PlotViewport, by translation: CGSize, graphWidth: CGFloat) -> PlotViewport {
        guard graphWidth > 0 else { return view }
        let unit = 2 * view.limit / graphWidth
        return PlotViewport(limit: view.limit,
                            center: CGPoint(x: min(100_000, max(-100_000, view.center.x - translation.width * unit)),
                                            y: min(100_000, max(-100_000, view.center.y + translation.height * unit))))
    }

    private func save(_ view: PlotViewport) {
        limit = view.limit
        center?.wrappedValue = view.center
    }

}
