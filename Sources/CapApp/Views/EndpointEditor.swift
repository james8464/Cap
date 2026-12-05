import CapCore
import SwiftUI

struct EndpointEditor: View {
    @Environment(\.dismiss) private var dismiss
    var model: WorkspaceModel
    let original: EndpointProfile?
    @State private var draft: EndpointProfile
    @State private var preset = Preset.custom
    @State private var newKey = ""
    @State private var error: String?
    @State private var testResult: EndpointVerification?
    @State private var testing: Task<Void, Never>?
    @State private var confirmRemoval = false

    init(model: WorkspaceModel, original: EndpointProfile?) {
        self.model = model
        self.original = original
        _draft = State(initialValue: original ?? EndpointProfile())
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(original == nil ? "Add Endpoint" : "Edit Endpoint")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

            Form {
                Section("Connection") {
                    if original == nil {
                        Picker("Preset", selection: $preset) {
                            ForEach(Preset.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .onChange(of: preset) { _, value in value.apply(to: &draft) }
                    }
                    TextField("Name", text: $draft.name)
                    TextField("Endpoint URL", text: $draft.address, prompt: Text("https://"))
                        .autocorrectionDisabled()
                    TextField("Model ID", text: $draft.model)
                        .autocorrectionDisabled()
                    Picker("Protocol", selection: $draft.api) {
                        ForEach(EndpointAPI.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Authentication") {
                    Picker("Method", selection: $draft.auth) {
                        ForEach(EndpointAuth.allCases) { Text($0.title).tag($0) }
                    }
                    if draft.auth != .none {
                        SecureField("API key", text: $newKey,
                                    prompt: Text(original == nil ? "Stored in Keychain" : "Leave blank to keep saved key"))
                        if let original, !EndpointKeys.sameScope(original, draft) {
                            Text("Enter a key for the new URL or authentication method.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    DisclosureGroup("Model Options") {
                        Toggle("Model accepts images", isOn: $draft.acceptsImages)
                        if draft.api == .chat || draft.api == .responses {
                            Picker("Reasoning effort", selection: $draft.reasoning) {
                                Text("Provider default").tag(nil as EndpointReasoning?)
                                ForEach(EndpointReasoning.allCases) { Text($0.title).tag(Optional($0)) }
                            }
                        }
                        TextField("Maximum output tokens", value: $draft.maxOutputTokens, format: .number.grouping(.never))
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 390)
            .disabled(testing != nil)

            if error != nil || testResult != nil {
                testFeedback
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
            }
            WindowActionBar {
                if original != nil {
                    Button("Remove…", role: .destructive) { confirmRemoval = true }
                        .accessibilityLabel("Remove Endpoint")
                        .disabled(testing != nil)
                }
                Button("Test Connection", action: testConnection)
                    .disabled(testing != nil)
                    .help("Sends a sample question and, when enabled, a generated test image.")
                if testing != nil { ProgressView().controlSize(.small).accessibilityLabel("Testing connection") }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(testing != nil)
            }
        }
        .frame(width: 570)
        .onChange(of: draft) { _, _ in clearTestResult() }
        .onChange(of: newKey) { _, _ in clearTestResult() }
        .onDisappear { testing?.cancel() }
        .confirmationDialog("Remove this endpoint?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            if let original {
                Button("Remove Endpoint", role: .destructive) {
                    perform { try model.deleteEndpoint(original) }
                }
            }
        }
    }

    private var testFeedback: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
            }
            if let testResult {
                Label("Text verified", systemImage: "checkmark.circle")
                switch testResult.images {
                case .notConfigured:
                    Text("Image testing is off for this profile.")
                case .verified:
                    Label("Image input verified", systemImage: "checkmark.circle")
                case .failed(let reason):
                    Label("Image test failed. \(reason)", systemImage: "exclamationmark.circle")
                }
            }
        }
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func testConnection() {
        clearTestResult()
        let profile = normalizedDraft
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        testing = Task {
            defer { testing = nil }
            do {
                testResult = try await model.testEndpoint(profile, newKey: key)
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func clearTestResult() {
        error = nil
        testResult = nil
    }

    private var normalizedDraft: EndpointProfile {
        var profile = draft
        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.address = profile.address.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.model = profile.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return profile
    }

    private func save() {
        perform {
            try model.saveEndpoint(normalizedDraft, newKey: newKey.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private enum Preset: String, CaseIterable, Identifiable {
    case custom = "Custom"
    case openAI = "OpenAI"
    case anthropic = "Anthropic"
    case gemini = "Google Gemini"
    case openCodeGo = "OpenCode Go DeepSeek Flash"
    case openCodeChat = "OpenCode Chat Completions"
    case openCodeResponses = "OpenCode Responses"
    case openCodeMessages = "OpenCode Messages"

    var id: Self { self }

    func apply(to profile: inout EndpointProfile) {
        profile.model = ""
        profile.reasoning = nil
        profile.name = self == .custom ? "" : rawValue
        profile.auth = self == .custom ? .none : .bearer
        profile.acceptsImages = [.openAI, .anthropic, .gemini].contains(self)
        switch self {
        case .custom:
            profile.api = .chat
            profile.address = ""
        case .openAI:
            profile.api = .responses
            profile.address = "https://api.openai.com/v1/responses"
        case .anthropic:
            profile.api = .messages
            profile.address = "https://api.anthropic.com/v1/messages"
            profile.auth = .anthropicKey
        case .gemini:
            profile.api = .gemini
            profile.address = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
            profile.auth = .googleKey
        case .openCodeGo:
            let id = profile.id
            profile = .openCodeGo
            profile.id = id
        case .openCodeChat:
            profile.api = .chat
            profile.address = "https://opencode.ai/inference/openai/v1/chat/completions"
        case .openCodeResponses:
            profile.api = .responses
            profile.address = "https://opencode.ai/inference/openai/v1/responses"
        case .openCodeMessages:
            profile.api = .messages
            profile.address = "https://opencode.ai/inference/anthropic/v1/messages"
        }
    }
}
