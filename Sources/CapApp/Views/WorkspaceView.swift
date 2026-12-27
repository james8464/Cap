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
    private enum Field { case question, instructions }

    @Bindable var model: WorkspaceModel
    let showModels: () -> Void
    @FocusState private var focus: Field?

    var body: some View {
        @Bindable var preferences = model.preferences
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Ask a Question")
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Toggle("Deep analysis", isOn: $preferences.deep)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help("Allow more time for reasoning and use the built-in calculator for supported counting questions.")
                }
                editor
            }
            .workArea(maxWidth: 780)
            WindowActionBar {
                ModelDestination(model: model, showModels: showModels)
                Spacer()
                Text("⌘↩")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Button("Answer Question", action: model.ask)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(model.question.allSatisfy(\.isWhitespace))
                    .fixedSize()
            }
        }
        .defaultFocus($focus, .question)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextEditor(text: $model.question)
                .font(.title3)
                .scrollContentBackground(.hidden)
                .focused($focus, equals: .question)
                .overlay(alignment: .topLeading) {
                    if model.question.isEmpty {
                        Text("Type or paste a question…")
                            .font(.title3)
                            .foregroundStyle(Color(nsColor: .placeholderTextColor))
                            .padding(.horizontal, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Question")
                .accessibilityIdentifier("question.text")
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "text.alignleft").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Additional instructions (optional)", text: $model.hint, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focus, equals: .instructions)
                    .accessibilityLabel("Additional instructions")
                    .accessibilityIdentifier("question.instructions")
                if !model.hint.isEmpty {
                    Button("Clear Instructions", systemImage: "xmark.circle.fill") {
                        model.hint = ""
                        focus = .instructions
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Clear Instructions")
                }
            }
        }
        .textFieldStyle(.plain)
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(focus == nil ? AnyShapeStyle(.separator) : AnyShapeStyle(Color.accentColor),
                              lineWidth: focus == nil ? 1 : 2)
                .allowsHitTesting(false)
        }
    }
}

private struct ModelDestination: View {
    let model: WorkspaceModel
    let showModels: () -> Void

    var body: some View {
        let endpoint = model.selectedEndpoint
        let host = try? endpoint?.validatedURL().host
        let name = model.providerLabel
        Button(action: showModels) {
            HStack(spacing: 8) {
                Image(systemName: endpoint == nil ? "desktopcomputer" : "network")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.callout.weight(.medium))
                    Text(endpoint == nil ? "On this Mac" : host ?? "Check endpoint settings")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Models")
        .accessibilityValue([name, host].compactMap { $0 }.joined(separator: ", "))
        .help("Open Models settings")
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
