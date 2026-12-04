import CapCore
import SwiftUI

struct CapAnswerDetail: View {
    let model: WorkspaceModel
    let answer: Answer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AnswerContent(answer: answer)
                if model.didCopy(answer) {
                    HStack {
                        Label("Copied", systemImage: "checkmark")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Restore Previous Clipboard", action: model.restoreClipboard)
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 460, minHeight: 270)
    }
}

struct AnswerContent: View {
    let answer: Answer

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if !answer.summary.isEmpty {
                Text(markdown(answer.summary))
                    .font(.title.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("answer.summary")
            }
            if answer.requiresReview {
                Label(answer.incomplete ? "Review needed · Partial answer" : "Review needed",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.medium))
            } else if answer.isCalculated {
                Label("Calculated", systemImage: "checkmark.circle")
                    .font(.callout.weight(.medium))
            }
            let choices = answer.choices.joined(separator: ", ")
            if !choices.isEmpty, choices != answer.summary {
                Text(answer.choices.count == 1 ? "Choice \(choices)" : "Choices \(choices)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !answer.explanation.isEmpty {
                Text(answer.calculation == nil ? markdown(answer.explanation) : AttributedString(answer.explanation))
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .accessibilityIdentifier("answer.explanation")
            }
            if let reading = answer.figureReading, !reading.isEmpty {
                section("Read from Figure") { Text(reading) }
            }
            if let evidence = answer.evidence, !evidence.isEmpty {
                section("Evidence") { lines(evidence) }
            }
            if let assumptions = answer.assumptions, !assumptions.isEmpty {
                section("Assumptions") { lines(assumptions) }
            }
            if let steps = answer.steps, !steps.isEmpty {
                section("Steps") {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)")
                    }
                }
            }
            if let calculation = answer.calculation {
                section("Exact Calculation") {
                    Text(calculation.description)
                    if answer.summary != calculation.result.formatted() {
                        Text(calculation.result.formatted())
                            .monospacedDigit()
                            .accessibilityIdentifier("answer.calculated")
                    }
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lines(_ items: [String]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in Text(item) }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content().foregroundStyle(.secondary)
        }
    }

    private func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        // Keep model-provided URLs inert.
        var value = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        value.link = nil
        return value
    }
}

struct FloatingAnswerView: View {
    let model: WorkspaceModel
    let close: () -> Void
    let details: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(model.phase.busy ? model.phase.title : (model.error == nil ? "Cap Answer" : "Capture Failed"))
                    .font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            if model.phase.busy {
                HStack {
                    ProgressView().controlSize(.small).accessibilityLabel(model.phase.title)
                    Spacer()
                    Button("Cancel", action: model.cancel)
                }
            } else if let error = model.error {
                Text(error).font(.callout).lineLimit(4)
            } else if let preview = model.answerPreview(limit: 80) {
                Text(preview).font(.title3.weight(.semibold)).lineLimit(2)
                Button("Read Full Answer", action: details)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .frame(width: 332, height: 140, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: model.phase) { _, phase in
            if phase == .idle { close() }
        }
    }
}
