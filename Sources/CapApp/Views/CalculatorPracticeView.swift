import CapCore
import SwiftUI

struct CalculatorPracticeView: View {
    @State private var example = CountingExample.screenshot
    @State private var question = CountingExample.screenshot.question
    @State private var otherTotal = ""
    @State private var result: CountingPractice.Outcome = .empty
    @State private var checkedText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Try the calculator").font(.title2.bold())
            Text("Edit a question to see which numbers Cap reads. Everything here stays in this window. No model, screenshot or history entry.")
                .foregroundStyle(.secondary)

            HStack {
                Picker("Example", selection: $example) {
                    ForEach(CountingExample.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .fixedSize()
                Spacer()
                Button("Reset Example") { reset() }
            }
            .onChange(of: example) { _, _ in reset() }

            TextField("Counting question", text: $question, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
                .accessibilityLabel("Counting question")
                .onChange(of: question) { _, _ in otherTotal = "" }

            if question == example.question {
                Label(example.hint, systemImage: "lightbulb")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Divider()
            if checkedText == question {
                outcome
            } else {
                ProgressView("Checking question…").controlSize(.small)
            }
        }
        .task(id: question) { [input = question] in
            do {
                try await Task.sleep(for: .milliseconds(200))
                let next = try await CountingPractice.evaluate(input)
                try Task.checkCancellation()
                result = next
                checkedText = input
            } catch is CancellationError {
                // Edits cancel the old calculation before a new result can appear.
            } catch {
                guard !Task.isCancelled else { return }
                result = .invalid(error.localizedDescription)
                checkedText = input
            }
        }
    }

    private func reset() {
        question = example.question
        otherTotal = ""
    }

    @ViewBuilder private var outcome: some View {
        switch result {
        case .empty:
            Text("Enter a counting question or reset the example.")
        case .unsupported:
            Label("Cap couldn’t read every condition.", systemImage: "questionmark.circle")
                .font(.headline)
            Text("Try the wording in an example. Cap leaves the result blank if it can’t account for the whole question.")
        case let .invalid(reason):
            Label(reason, systemImage: "exclamationmark.triangle")
        case let .solved(answer):
            if let calculation = answer.calculation {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Calculator result").font(.headline)
                        Text(answer.summary).font(.largeTitle.monospacedDigit()).textSelection(.enabled)
                        Text(calculation.description).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                DisclosureGroup("How Cap counted") {
                    Text(answer.explanation).textSelection(.enabled).padding(.top, 6)
                }
                Text("Compare another answer").font(.headline)
                TextField("Enter the final number only", text: $otherTotal)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Other answer")
                if let feedback = CountingPractice.comparison(otherTotal, against: calculation.result) {
                    Text(feedback)
                }
            }
        }
    }
}
