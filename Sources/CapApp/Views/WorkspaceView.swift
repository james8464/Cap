import SwiftUI

struct WorkspaceView: View {
    @Bindable var model: WorkspaceModel
    let showModels: () -> Void
    let reselectCapture: () -> Void

    var body: some View {
        Group {
            if model.phase == .reviewing, let draft = model.captureDraft {
                CaptureReviewView(model: model, draft: draft, reselectCapture: reselectCapture)
            } else if model.phase.busy || model.answer != nil || model.error != nil {
                ResultView(model: model, showModels: showModels)
            } else {
                QuestionComposer(model: model, showModels: showModels)
            }
        }
        .frame(minWidth: 560, minHeight: 345)
    }
}

private struct QuestionComposer: View {
    @Bindable var model: WorkspaceModel
    let showModels: () -> Void
    @FocusState private var editingQuestion: Bool

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(spacing: 0) {
            modelRow.padding(.horizontal, 18)
            Divider()
            QuestionEditor(text: $model.question, placeholder: "Type or paste a question…")
                .focused($editingQuestion)
                .accessibilityLabel("Question")
                .accessibilityIdentifier("question.text")
            Divider()
            InstructionsField(text: $model.hint)
                .accessibilityIdentifier("question.instructions")
                .padding(.horizontal, 18)
            WindowActionBar {
                Toggle("Deep analysis", isOn: $preferences.deep)
                    .toggleStyle(.checkbox)
                    .help("Allow more time for reasoning and use the built-in calculator for supported counting questions.")
                Spacer()
                Button("Ask", action: model.ask)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.question.allSatisfy(\.isWhitespace))
                    .help("Ask (⌘Return)")
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .defaultFocus($editingQuestion, true)
    }

    private var modelRow: some View {
        @Bindable var preferences = model.preferences
        let endpoint = model.selectedEndpoint
        return HStack(spacing: 8) {
            Text("Model").foregroundStyle(.secondary)
            Menu {
                Section("Ollama on This Mac") {
                    Button { useLocal("") } label: {
                        option("Automatic", selected: endpoint == nil && preferences.model.isEmpty)
                    }
                    ForEach(model.models) { local in
                        Button { useLocal(local.name) } label: {
                            option(local.name, selected: endpoint == nil && preferences.model == local.name)
                        }
                    }
                }
                ForEach(preferences.endpoints) { profile in
                    Button { preferences.endpointID = profile.id.uuidString } label: {
                        option(profile.name, selected: endpoint?.id == profile.id)
                    }
                }
                Divider()
                Button("Manage Models…", action: showModels)
            } label: {
                Text(model.providerLabel).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 280, alignment: .leading)
            .accessibilityLabel("Model")
            .accessibilityValue(model.providerLabel)
            Spacer(minLength: 0)
            Text(endpoint == nil ? "On this Mac" : (try? endpoint?.validatedURL().host) ?? "Check endpoint settings")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(endpoint?.address ?? "Ollama on this Mac")
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private func option(_ name: String, selected: Bool) -> some View {
        if selected { Label(name, systemImage: "checkmark") }
        else { Text(name) }
    }

    private func useLocal(_ name: String) {
        model.preferences.model = name
        model.preferences.endpointID = ""
    }
}

struct InstructionsField: View {
    @Binding var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Instructions").foregroundStyle(.secondary)
            TextField("Additional instructions", text: $text,
                      prompt: Text("Optional").foregroundColor(Color(nsColor: .placeholderTextColor)), axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.plain)
                .accessibilityLabel("Additional instructions")
        }
        .padding(.vertical, 10)
    }
}

struct QuestionEditor: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(Color(nsColor: .placeholderTextColor))
                        .padding(.horizontal, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 14)
    }
}

struct WindowActionBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .background(.bar)
    }
}

extension View {
    func workArea(maxWidth: CGFloat = 640) -> some View {
        frame(maxWidth: maxWidth, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}
