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
    var alternatives: [String] = []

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
    let alternatives: [String]
    let updating: Bool
    let insert: (MathInsertion) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var expression: String
    @State private var limit: Double
    @State private var noRoom = false

    init(input: String, alternatives: [String] = [], updating: Bool = false, limit: Double = 10, insert: @escaping (MathInsertion) -> Bool) {
        _expression = State(initialValue: input)
        _limit = State(initialValue: updating ? limit : (PageMath(input)?.graph.map { MathPlot.fitting($0, preferred: limit).limit } ?? limit))
        self.alternatives = alternatives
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
                .font(FolioStyle.display(22))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .accessibilityIdentifier("mathExpression")
            if !alternatives.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(alternatives, id: \.self) { reading in
                            Button(reading) { expression = reading }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Use reading " + reading)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let answer = math?.answer {
                        Text(math?.isEquation == true ? answer : "= " + answer)
                            .font(FolioStyle.display(25))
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
            Text(plot.function.displayTitle).font(FolioStyle.display(22))
                .accessibilityIdentifier("mathPlotExpression")
            if plot.function.usesResidual {
                Text("Solutions lie on the horizontal axis.").font(.caption).foregroundStyle(FolioStyle.muted)
            }
            PlotPaper(function: plot.function, dark: false, limit: $limit)
                .frame(maxWidth: 330)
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

    private func finish(_ action: MathInsertion) {
        if insert(action) { dismiss() } else { noRoom = true }
    }
}
