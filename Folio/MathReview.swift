import Charts
import SwiftUI

struct MathPrompt: Identifiable {
    let id = UUID()
    let pageID: UUID
    let row: MathInkRow
    let input: String
    let needsReview: Bool
    var answerInserted = false
    var graphInserted = false
    var linkedRevision: UUID? = nil

    var endsInEquals: Bool {
        (row.hasEquals && row.rightSide.isEmpty) ||
            input.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("=")
    }

    func preview(answer: String) -> String {
        var expression = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if expression.hasSuffix("=") { expression.removeLast() }
        return expression.trimmingCharacters(in: .whitespacesAndNewlines) + " = " + answer
    }
}

enum MathInsertion {
    case answer(input: String)
    case plot(input: String, limit: Double)
    case update(input: String, limit: Double)
}

struct MathReview: View {
    let updating: Bool
    let insert: (MathInsertion) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var expression: String
    @State private var limit: Double
    @State private var noRoom = false

    init(input: String, updating: Bool = false, limit: Double = 10, insert: @escaping (MathInsertion) -> Bool) {
        _expression = State(initialValue: input)
        _limit = State(initialValue: limit)
        self.updating = updating
        self.insert = insert
    }

    var body: some View {
        let math = PageMath(expression)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Solve or plot").font(FolioStyle.display(25)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelMath")
            }
            TextField("Expression", text: $expression, prompt: Text("2x + 3 = 11 or y = x²"))
                .font(.system(.title3, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .accessibilityIdentifier("mathExpression")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let answer = math?.answer {
                        Text(math?.isEquation == true ? answer : "= " + answer)
                            .font(.system(.title2, design: .monospaced).weight(.semibold))
                            .accessibilityIdentifier("mathAnswer")
                        if !updating {
                            Button("Write answer on page", systemImage: "pencil.line") {
                                finish(.answer(input: expression))
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("insertMathResult")
                        }
                    }
                    if let message = math?.message {
                        Text(message).font(.subheadline).foregroundStyle(FolioStyle.muted)
                    }
                    if let function = math?.graph {
                        plotControls(MathPlot(function: function, limit: limit))
                    }
                    if updating, math != nil {
                        Button("Update linked math") { finish(.update(input: expression, limit: limit)) }
                            .buttonStyle(.borderedProminent)
                    }
                    if math == nil {
                        Text("Try \(Text("12 × 8").monospaced()), \(Text("2x + 3 = 11").monospaced()), or \(Text("y = x²").monospaced()).")
                            .font(.subheadline).foregroundStyle(FolioStyle.muted)
                    }
                    if noRoom {
                        Text("There isn’t enough open space near this equation.")
                            .font(.subheadline).foregroundStyle(FolioStyle.accent)
                            .accessibilityIdentifier("mathPlacementError")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.top)
        }
        .foregroundStyle(FolioStyle.ink)
        .padding(20)
        .frame(maxWidth: 470, maxHeight: 545)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 390)
        #endif
        .background(FolioStyle.sheet)
        .presentationDetents([.large])
        .onChange(of: expression) { _, _ in noRoom = false }
    }

    private func plotControls(_ plot: MathPlot) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(plot.function.title).font(.system(.subheadline, design: .monospaced))
                .accessibilityIdentifier("mathPlotExpression")
            if plot.function.usesResidual {
                Text("A solution is an x-intercept.").font(.caption).foregroundStyle(FolioStyle.muted)
            }
            Picker("Axis range", selection: $limit) {
                Text("±5").tag(5.0)
                Text("±10").tag(10.0)
                Text("±20").tag(20.0)
            }
            .pickerStyle(.segmented)
            if plot.segments.isEmpty {
                Text("No part of this curve is visible in the selected range.").font(.caption)
            } else {
                Chart {
                    RuleMark(x: .value("x", 0)).foregroundStyle(FolioStyle.muted.opacity(0.55))
                    RuleMark(y: .value("y", 0)).foregroundStyle(FolioStyle.muted.opacity(0.55))
                    ForEach(plot.segments.indices, id: \.self) { series in
                        ForEach(plot.segments[series], id: \.x) { point in
                            graphPoint(point, segment: series)
                        }
                    }
                }
                .chartXScale(domain: -plot.limit...plot.limit)
                .chartYScale(domain: -plot.limit...plot.limit)
                .frame(height: 185)
                .accessibilityLabel("Graph of \(plot.function.title)")
            }
            if !updating {
                Button("Plot on page", systemImage: "chart.xyaxis.line") {
                    finish(.plot(input: expression, limit: plot.limit))
                }
                .buttonStyle(.bordered)
                .disabled(plot.segments.isEmpty)
                .accessibilityIdentifier("insertMathPlot")
            }
        }
        .onChange(of: limit) { _, _ in noRoom = false }
    }

    private func graphPoint(_ point: CGPoint, segment: Int) -> some ChartContent {
        let horizontal = PlottableValue.value("x", Double(point.x))
        let vertical = PlottableValue.value("y", Double(point.y))
        let series = PlottableValue.value("Segment", String(segment))
        return LineMark(x: horizontal, y: vertical, series: series)
            .foregroundStyle(Color(cgColor: Pigment.ocean.color))
            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
    }

    private func finish(_ action: MathInsertion) {
        if insert(action) { dismiss() } else { noRoom = true }
    }
}
