import CapCore
import SwiftUI

struct CapAnswerDetail: View {
    let model: WorkspaceModel
    let answer: Answer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                AnswerContent(answer: answer)
                    .workArea(maxWidth: 600)
            }
            if model.didCopy(answer) {
                WindowActionBar {
                    Label("Copied", systemImage: "checkmark")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Previous Clipboard", action: model.restoreClipboard)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 270)
    }
}

struct AnswerContent: View {
    let answer: Answer

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                headline
            }
            if !answer.summary.isEmpty && !answer.explanation.isEmpty { Divider() }
            if !answer.explanation.isEmpty {
                Text(answer.calculation == nil ? markdown(answer.explanation) : AttributedString(answer.explanation))
                    .font(.body)
                    .lineSpacing(4)
                    .accessibilityIdentifier("answer.explanation")
            }
            supportingDetails
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var headline: some View {
        if !answer.summary.isEmpty {
            Text(markdown(answer.summary))
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("answer.summary")
        }
        if answer.requiresReview {
            Label(answer.incomplete ? "Review needed · Partial answer" : "Review needed",
                  systemImage: "exclamationmark.triangle")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
        } else if answer.isCalculated {
            Label("Calculated", systemImage: "checkmark.circle")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
        }
        let choices = answer.choices.joined(separator: ", ")
        if !choices.isEmpty, choices != answer.summary {
            Text(answer.choices.count == 1 ? "Choice \(choices)" : "Choices \(choices)")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var supportingDetails: some View {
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

    static let size = CGSize(width: 350, height: 146)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if model.phase.busy {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                } else {
                    Image(systemName: model.error == nil ? "text.bubble" : "exclamationmark.circle")
                        .accessibilityHidden(true)
                }
                Text(model.phase.busy ? model.phase.title : (model.error == nil ? "Cap Answer" : "Capture Failed"))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)

            if let error = model.error {
                Text(error).font(.callout).lineLimit(4)
            } else if let preview = model.answerPreview(limit: 100) {
                Text(preview).font(.title3.weight(.semibold)).lineLimit(2)
            }

            Spacer(minLength: 0)
            HStack {
                if model.answer?.requiresReview == true {
                    Label("Review needed", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.phase.busy {
                    Button("Cancel", role: .cancel, action: model.cancel)
                } else if let answer = model.answer {
                    if !answer.clipboardText.isEmpty && !model.hasCopied {
                        Button("Copy Answer", systemImage: "document.on.document", action: model.copyAnswer)
                            .labelStyle(.iconOnly)
                            .help("Copy Answer")
                    } else if model.hasCopied {
                        Label("Copied", systemImage: "checkmark")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Button("Read Full Answer", action: details)
                }
            }
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .onChange(of: model.phase) { _, phase in
            if phase == .idle || phase == .reviewing { close() }
        }
    }
}
