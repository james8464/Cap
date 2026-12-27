import CapCore
import SwiftUI

struct CapAnswerDetail: View {
    let model: WorkspaceModel
    let answer: Answer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                AnswerContent(answer: answer, model: model)
                    .workArea(maxWidth: 600)
            }
            if model.didCopy(answer) {
                WindowActionBar {
                    Label("Copied", systemImage: "checkmark.circle")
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
    let model: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                headline
                SignalStatus(answer: answer, model: model)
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
                .font((answer.summary.utf8.count > 140 ? Font.title2 : .largeTitle).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("answer.summary")
        }
        HStack(spacing: 12) {
            if let choice = answer.choiceLabel {
                Label(choice, systemImage: "checklist")
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
            }
            if answer.isCalculated {
                Label("Calculated", systemImage: "function")
            } else if !answer.model.isEmpty {
                Label(answer.model, systemImage: "cpu")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(answer.model)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        if answer.requiresReview {
            Label {
                Text("**Review needed** · \(reviewReason)")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .accessibilityIdentifier("answer.review")
        }
    }

    private var reviewReason: String {
        if answer.incomplete { return "Partial answer" }
        if answer.unresolvedChoice { return "Check the option labels" }
        if answer.lowConfidence { return "The model is unsure" }
        if answer.kind == .unknown { return "Unrecognized question type" }
        return "The model didn’t report its confidence"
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
                ForEach(steps.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1).").font(.body.monospacedDigit().weight(.medium))
                        Text(steps[index])
                    }
                    .accessibilityElement(children: .combine)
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
        ForEach(items.indices, id: \.self) { index in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if items.count > 1 { Text("•").accessibilityHidden(true) }
                Text(items[index])
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content().lineSpacing(3)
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

private extension Answer {
    var choiceLabel: String? {
        guard !unresolvedChoice else { return nil }
        if kind == .dropdown, let dropdownPosition { return "Option \(dropdownPosition)" }
        let labels = choices.joined(separator: ", ")
        guard !labels.isEmpty, labels != summary else { return nil }
        return choices.count == 1 ? "Choice \(labels)" : "Choices \(labels)"
    }
}

// Keep signal updates independent of the formatted answer.
private struct SignalStatus: View {
    let answer: Answer
    let model: WorkspaceModel

    var body: some View {
        if model.answer == answer, let status = model.pulseStatus {
            Label(status, systemImage: "capslock").font(.callout).foregroundStyle(.secondary)
            if model.canRetrySignal && model.preferences.pulses {
                Button("Retry Caps Lock Signal", action: model.retrySignal)
            }
        }
    }
}

struct FloatingAnswerView: View {
    let model: WorkspaceModel
    let close: () -> Void
    let details: () -> Void

    static let size = CGSize(width: 360, height: 152)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if model.phase.busy {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                } else {
                    Image(systemName: model.error == nil ? "text.bubble.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.error == nil ? Color.accentColor : .orange)
                        .accessibilityHidden(true)
                }
                Text(model.phase.busy ? model.phase.title : (model.error == nil ? "Cap Answer" : "Action Needed"))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Close")
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)

            if model.phase == .analyzing {
                Text(model.analysisStarted, style: .timer).monospacedDigit()
            } else if let error = model.error {
                Text(error).font(.callout).lineLimit(4).help(error)
            } else if let answer = model.answer {
                let preview = answer.summary.isEmpty ? answer.explanation : answer.summary
                let choice = answer.choiceLabel.map { $0 + " · " } ?? ""
                Text(choice + String(preview.prefix(150)))
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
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
                    if (!answer.summary.isEmpty || !answer.explanation.isEmpty) && !model.hasCopied {
                        Button("Copy Answer", systemImage: "doc.on.doc", action: model.copyAnswer)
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
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.separator).allowsHitTesting(false)
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .idle || phase == .reviewing { close() }
        }
    }
}
