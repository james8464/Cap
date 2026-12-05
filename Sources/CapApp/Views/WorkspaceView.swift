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
                QuestionComposer(model: model)
            }
        }
        .frame(minWidth: 560, minHeight: 345)
    }
}

private struct QuestionComposer: View {
    @Bindable var model: WorkspaceModel
    @State private var showOptions = false
    @FocusState private var editingQuestion: Bool

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Ask a Question")
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    TextField("Type or paste a question…", text: $model.question, axis: .vertical)
                        .font(.title3)
                        .lineLimit(5...12)
                        .padding(12)
                        .textFieldStyle(.plain)
                        .background(.background, in: RoundedRectangle(cornerRadius: 9))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(editingQuestion ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator))
                                .allowsHitTesting(false)
                        }
                        .focused($editingQuestion)
                        .accessibilityLabel("Question")
                    DisclosureGroup("Answer Options", isExpanded: $showOptions) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("Additional instructions", text: $model.hint)
                                .textFieldStyle(.roundedBorder)
                            Toggle("Deep analysis", isOn: $preferences.deep)
                        }
                        .padding(.top, 10)
                    }
                }
                .workArea()
            }
            WindowActionBar {
                if let endpoint = model.selectedEndpoint {
                    Label(endpoint.name, systemImage: "network")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Answer Question", action: model.ask)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(model.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .defaultFocus($editingQuestion, true)
    }
}

struct WindowActionBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) { content }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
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
