import SwiftUI

struct ResultView: View {
    let model: WorkspaceModel
    let showModels: () -> Void
    @State private var showSource = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.phase.busy {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                    Text(model.phase.title).font(.headline)
                    Spacer()
                    Button("Cancel", action: model.cancel)
                        .keyboardShortcut(.escape, modifiers: [])
                }
            }
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .textSelection(.enabled)
                if model.needsCapturePermission {
                    Button("Open Screen Recording Settings", action: CaptureService.requestAccess)
                } else if model.selectedEndpoint != nil {
                    Button("Review Endpoint", action: showModels)
                } else if model.models.isEmpty {
                    Button("Reconnect Ollama") { Task { await model.reconnect() } }
                }
            }
            if let answer = model.answer {
                AnswerContent(answer: answer)
                HStack {
                    Button(model.hasCopied ? "Copied" : "Copy Answer", action: model.copyAnswer)
                        .disabled(answer.clipboardText.isEmpty)
                    if model.canRestoreClipboard {
                        Button("Restore Previous Clipboard", action: model.restoreClipboard)
                    }
                }
            }
            if let notice = model.feedbackNotice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
            }
            if model.captureDraft != nil, !model.phase.busy {
                Button("Edit Capture & Retry…", action: model.editCapture)
            }
            if model.currentImage != nil || !model.recognizedText.isEmpty {
                DisclosureGroup("Source", isExpanded: $showSource) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let image = model.currentImage {
                            Image(image, scale: 1, label: Text("Captured question"))
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 290)
                        }
                        if !model.recognizedText.isEmpty {
                            Text(model.recognizedText)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                                .accessibilityIdentifier("answer.source")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
