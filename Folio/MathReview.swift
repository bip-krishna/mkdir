import SwiftUI

struct MathPrompt: Identifiable {
    let id = UUID()
    let pageID: UUID
    let row: MathInkRow
    let input: String
    let needsReview: Bool

    var appearsAfterEquals: Bool {
        row.hasEquals || input.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("=")
    }

    func preview(answer: String) -> String {
        var expression = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if expression.hasSuffix("=") { expression.removeLast() }
        return expression.trimmingCharacters(in: .whitespacesAndNewlines) + " = " + answer
    }
}

struct MathReview: View {
    let insert: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var expression: String
    @State private var noRoom = false

    init(input: String, insert: @escaping (String) -> Bool) {
        _expression = State(initialValue: input)
        self.insert = insert
    }

    var body: some View {
        let answer = MathCalculation.result(for: expression)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Solve math").font(FolioStyle.display(25)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelMath")
            }
            TextField("Expression", text: $expression, prompt: Text("12 × 8"))
                .font(.system(.title3, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .accessibilityIdentifier("mathExpression")
            if let answer {
                Text("= " + answer).font(.system(.title2, design: .monospaced).weight(.semibold))
                    .accessibilityIdentifier("mathAnswer")
            } else {
                Text("Enter a calculation such as 12 × 8 or sqrt(81).")
                    .font(.subheadline).foregroundStyle(FolioStyle.muted)
            }
            if noRoom {
                Text("There isn’t room beside this selection. Move it or try another spot.")
                    .font(.subheadline).foregroundStyle(FolioStyle.accent)
            }
            Button("Insert result on page") {
                if insert(expression) { dismiss() } else { noRoom = true }
            }
            .buttonStyle(.borderedProminent)
            .disabled(answer == nil)
            .accessibilityIdentifier("insertMathResult")
        }
        .foregroundStyle(FolioStyle.ink)
        .padding(20)
        .frame(maxWidth: 430)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(FolioStyle.sheet)
        .presentationDetents([.medium])
        .onChange(of: expression) { _, _ in noRoom = false }
    }
}

extension Leaf {
    func mathAnswer(_ answer: String, for row: MathInkRow, afterEquals: Bool) -> PageText? {
        let text = afterEquals ? answer : "= " + answer
        let right = CGPoint(x: row.bounds.maxX + 8, y: max(3, row.bounds.midY - 10))
        let below = CGPoint(x: max(4, row.bounds.minX), y: row.bounds.maxY + 7)
        let source = Set(row.source.map(\.id))
        let otherInk = (ink ?? []).filter { !source.contains($0.id) }
            .map { MathInkRow.bounds(of: [$0]).insetBy(dx: -2, dy: -2) }
        let otherText = allText.map { occupiedArea(for: $0) }
        for origin in [right, below] {
            let block = PageText(origin: origin, text: text)
            let area = textArea(for: block)
            guard area.height >= 24,
                  Paper.fits(text, in: CGRect(x: 0, y: 0, width: area.width, height: 24)) else { continue }
            let resultBounds = occupiedArea(for: block)
            if !(otherText + otherInk).contains(where: { $0.intersects(resultBounds) }) { return block }
        }
        return nil
    }
}
