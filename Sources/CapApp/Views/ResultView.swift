import SwiftUI

struct ResultView: View {
    let model: WorkspaceModel
    let showModels: () -> Void

    var body: some View {
        if model.phase.busy {
            VStack(spacing: 12) {
                ProgressView().accessibilityHidden(true)
                Text(model.phase.title)
                    .font(.headline)
                    .accessibilityAddTraits(.updatesFrequently)
                if model.phase == .analyzing {
                    Text(model.analysisStarted, style: .timer).font(.title2.monospacedDigit())
                    Text("You can cancel and edit your " + (model.captureDraft == nil ? "question." : "capture."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button("Cancel", role: .cancel, action: model.cancel)
                    .keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let answer = model.answer {
                            AnswerContent(answer: answer, model: model)
                        } else if let error = model.error {
                            failure(error)
                        }
                        if let notice = model.feedbackNotice, model.answer?.requiresReview != true {
                            Text(notice).font(.callout).foregroundStyle(.secondary)
                        }
                        if model.captureDraft != nil || model.currentImage != nil || !model.recognizedText.isEmpty {
                            Divider()
                            AnswerSource(model: model)
                        }
                    }
                    .workArea()
                }
                actions
            }
        }
    }

    private func failure(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Couldn’t Get an Answer", systemImage: "exclamationmark.circle")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(error).textSelection(.enabled).foregroundStyle(.secondary)
            if model.needsCapturePermission {
                Button("Open Screen Recording Settings", action: CaptureService.requestAccess)
            } else if model.selectedEndpoint != nil {
                Button("Review Endpoint", action: showModels)
            } else if model.models.isEmpty {
                HStack {
                    Button(model.connecting ? "Reconnecting…" : "Reconnect Ollama") {
                        Task { await model.reconnect() }
                    }
                    .disabled(model.connecting)
                    Button("Open Models", action: showModels)
                }
                if let message = model.connectionError, message != error {
                    Text(message).foregroundStyle(.secondary)
                }
            } else {
                Button("Choose Model…", action: showModels)
            }
        }
    }

    private var actions: some View {
        WindowActionBar {
            let copied = model.hasCopied
            ViewThatFits(in: .horizontal) {
                actionRow(compact: false, copied: copied)
                actionRow(compact: true, copied: copied)
            }
        }
    }

    private func actionRow(compact: Bool, copied: Bool) -> some View {
        HStack(spacing: 10) {
            if model.captureDraft != nil {
                Button(compact ? "Edit Capture…" : "Edit Capture & Retry…", action: model.editCapture)
                    .keyboardShortcut("e")
            } else if !model.question.isEmpty {
                Button("Edit Question") { model.returnToQuestion() }
                    .keyboardShortcut("e")
            }
            Button("New Question") { model.returnToQuestion(clear: true) }
            Spacer()
            if let answer = model.answer {
                if copied {
                    Button(compact ? "Restore" : "Restore Previous Clipboard", action: model.restoreClipboard)
                        .accessibilityLabel("Restore Previous Clipboard")
                        .help("Restore Previous Clipboard")
                }
                Button(action: model.copyAnswer) {
                    Label(copied ? "Copied" : "Copy Answer", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .help("Copy Answer and Explanation (⇧⌘C)")
                .disabled(answer.summary.isEmpty && answer.explanation.isEmpty)
            }
        }
    }
}

private struct AnswerSource: View {
    let model: WorkspaceModel
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup("Source", isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                if let image = model.currentImage {
                    Image(image, scale: 1, label: Text("Captured question"))
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 285)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    HStack {
                        ImageInspectionButton(image: image)
                        if let draft = model.captureDraft, !draft.includeImage || !draft.sendsImage {
                            Text("Image excluded from request").foregroundStyle(.secondary)
                        }
                    }
                }
                if !model.recognizedText.isEmpty {
                    Text(model.recognizedText)
                        .accessibilityIdentifier("answer.source")
                }
                if let input = model.captureDraft?.input {
                    if !input.screenContext.isEmpty {
                        Text("App Details").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(input.screenContext).accessibilityIdentifier("answer.context")
                    }
                    if !input.choices.isEmpty {
                        Text("Dropdown Choices").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(input.choices.indices, id: \.self) { index in
                            Text("\(index + 1). \(input.choices[index])")
                        }
                    }
                    if !input.hint.isEmpty {
                        Text("Additional Instructions").font(.headline).accessibilityAddTraits(.isHeader)
                        Text(input.hint)
                    }
                }
            }
            .font(.callout)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
        }
    }
}
