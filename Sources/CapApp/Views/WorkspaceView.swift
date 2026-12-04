import SwiftUI

struct WorkspaceView: View {
    @Bindable var model: WorkspaceModel
    let showModels: () -> Void
    let reselectCapture: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if model.phase == .reviewing, let draft = model.captureDraft {
                    CaptureReviewView(model: model, draft: draft, reselectCapture: reselectCapture)
                } else {
                    QuestionComposer(model: model)
                }
                if model.phase != .reviewing, model.answer != nil || model.phase.busy || model.error != nil {
                    Divider()
                    ResultView(model: model, showModels: showModels)
                }
            }
            .frame(maxWidth: 650)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 520, minHeight: 420)
    }
}

private struct QuestionComposer: View {
    @Bindable var model: WorkspaceModel
    @State private var showOptions = false
    @FocusState private var editingQuestion: Bool

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(alignment: .leading, spacing: 10) {
            Text("Question")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextField("Type or paste a question", text: $model.question, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...8)
                .padding(10)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(editingQuestion ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator),
                                      lineWidth: editingQuestion ? 2 : 1)
                        .allowsHitTesting(false)
                }
                .focused($editingQuestion)
                .accessibilityLabel("Question")
            DisclosureGroup("Answer Options", isExpanded: $showOptions) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Additional instructions", text: $model.hint)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Deep analysis", isOn: $preferences.deep)
                }
                .padding(.vertical, 6)
            }
            HStack {
                if let endpoint = model.selectedEndpoint {
                    Text(endpoint.name).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Answer Question", action: model.ask)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(model.phase.busy || model.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
