import SwiftUI

struct ResultView: View {
    let model: WorkspaceModel
    let showModels: () -> Void
    @State private var showSource = false

    var body: some View {
        if model.phase.busy {
            VStack(spacing: 12) {
                ProgressView().accessibilityHidden(true)
                Text(model.phase.title)
                    .font(.headline)
                    .accessibilityAddTraits(.updatesFrequently)
                Button("Cancel", role: .cancel, action: model.cancel)
                    .keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let answer = model.answer {
                            AnswerContent(answer: answer)
                        } else if let error = model.error {
                            failure(error)
                        }
                        if let notice = model.feedbackNotice, model.answer?.requiresReview != true {
                            Text(notice).font(.callout).foregroundStyle(.secondary)
                        }
                        if model.currentImage != nil || !model.recognizedText.isEmpty {
                            Divider()
                            source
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
                Button("Reconnect Ollama") { Task { await model.reconnect() } }
            }
        }
    }

    private var source: some View {
        DisclosureGroup("Source", isExpanded: $showSource) {
            VStack(alignment: .leading, spacing: 12) {
                if let image = model.currentImage {
                    Image(image, scale: 1, label: Text("Captured question"))
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 285)
                }
                if !model.recognizedText.isEmpty {
                    Text(model.recognizedText)
                        .font(.callout)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("answer.source")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
        }
    }

    private var actions: some View {
        WindowActionBar {
            if model.captureDraft != nil {
                Button("Edit Capture & Retry…", action: model.editCapture)
            } else if !model.question.isEmpty {
                Button("Edit Question") { model.returnToQuestion() }
            }
            Button("New Question") { model.returnToQuestion(clear: true) }
            Spacer()
            if let answer = model.answer {
                if model.hasCopied {
                    Button("Restore Previous Clipboard", action: model.restoreClipboard)
                }
                Button(action: model.copyAnswer) {
                    Label(model.hasCopied ? "Copied" : "Copy Answer",
                          systemImage: model.hasCopied ? "checkmark" : "document.on.document")
                }
                .buttonStyle(.borderedProminent)
                .disabled(answer.clipboardText.isEmpty)
            }
        }
    }
}
