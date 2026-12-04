import ApplicationServices
import CapCore
import Observation
import ServiceManagement
import SwiftUI
import UserNotifications

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case guide = "How Cap Works"
    case answers = "Answers"
    case capture = "Capture & Privacy"
    case history = "History"
    case ai = "Models"
    case about = "About"

    var id: Self { self }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let terms: String
        switch self {
        case .general: terms = "startup login shortcut keyboard setup permission sample"
        case .guide: terms = "help example practice question"
        case .answers: terms = "clipboard copy paste notification sound caps lock blink light floating panel"
        case .capture: terms = "permission screen recording accessibility image quality screenshot OCR dropdown"
        case .history: terms = "saved answers delete clear"
        case .ai: terms = "AI service provider custom endpoint Ollama OpenAI Anthropic OpenCode Gemini API local"
        case .about: terms = "version diagnostic log"
        }
        let searchable = rawValue + " " + terms
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            searchable.localizedStandardContains(String($0))
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .guide: "play.rectangle"
        case .answers: "text.bubble"
        case .capture: "camera.viewfinder"
        case .history: "clock"
        case .ai: "cpu"
        case .about: "info.circle"
        }
    }
}

@MainActor
@Observable
final class SettingsNavigation {
    var page: SettingsPage = .general
}

struct CapSettings: View {
    @Bindable var model: WorkspaceModel
    @Bindable var navigation: SettingsNavigation
    var showSetup: (SetupStep) -> Void
    var showAnswer: (Answer) -> Void
    var updateTitle: (String) -> Void
    @State private var search = ""
    @State private var clearHistory = false
    @State private var startup = Self.loginItemRequested
    @State private var settingsError: String?
    @State private var notificationIssue: String?
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case editor(EndpointProfile?)
        case shortcut(CaptureMode)
        case privacy, diagnostics

        var id: String {
            switch self {
            case .editor(let profile): "endpoint:" + (profile?.id.uuidString ?? "new")
            case .shortcut(let mode): "shortcut:" + mode.rawValue
            case .privacy: "privacy"
            case .diagnostics: "diagnostics"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search Settings", text: $search)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            if let first = matchingPages.first { navigation.page = first }
                        }
                        .onExitCommand { search = "" }
                    if !search.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") { search = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(7)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)

                List(selection: $navigation.page) {
                    ForEach(matchingPages) { page in
                        Label {
                            Text(page.rawValue)
                        } icon: {
                            Image(systemName: page.symbol).foregroundStyle(.secondary)
                        }
                        .tag(page)
                    }
                }
                .listStyle(.sidebar)
                .overlay(alignment: .top) {
                    if matchingPages.isEmpty {
                        Text("No matching settings")
                            .foregroundStyle(.secondary)
                            .padding(10)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 186, ideal: 198, max: 220)
        } detail: {
            content(navigation.page)
        }
        .navigationSplitViewStyle(.balanced)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            startup = Self.loginItemRequested
            if SMAppService.mainApp.status == .enabled { settingsError = nil }
        }
        .toolbar(removing: .sidebarToggle)
        .frame(minWidth: 730, minHeight: 540)
        .onChange(of: navigation.page, initial: true) { _, page in updateTitle(page.rawValue) }
        .sheet(item: $sheet) { selection in
            switch selection {
            case .editor(let profile):
                EndpointEditor(model: model, original: profile)
            case .shortcut(let mode):
                ShortcutEditor(model: model, mode: mode)
            case .privacy:
                InformationSheet(title: "Privacy Policy", message: privacySummary)
            case .diagnostics:
                InformationSheet(title: "Diagnostic Log", message: diagnosticSummary)
            }
        }
        .confirmationDialog("Delete all saved answers on this Mac?", isPresented: $clearHistory, titleVisibility: .visible) {
            Button("Clear History", role: .destructive, action: model.clearHistory)
        }
    }

    private var matchingPages: [SettingsPage] {
        SettingsPage.allCases.filter { $0.matches(search) }
    }

    @ViewBuilder private func content(_ page: SettingsPage) -> some View {
        switch page {
        case .general: general
        case .guide: CapGuideView(model: model)
        case .answers: answers
        case .capture: capture
        case .history: history
        case .ai: providers
        case .about: about
        }
    }

    private var general: some View {
        Form {
            Section("Set Up Cap") {
                SettingRow("Answer service", detail: model.providerLabel) {
                    Button("Models…") { navigation.page = .ai }
                }
                SettingRow("Permissions", detail: model.screenAuthorized
                           ? "Screen & System Audio Recording is on."
                           : "Screen & System Audio Recording is off.") {
                    Button("Review") { showSetup(.permissions) }
                }
            }
            Section("Startup") {
                Toggle("Open Cap at login", isOn: Binding(get: { startup }, set: updateStartup))
                if let settingsError { SettingsDetail(settingsError) }
            }
            Section("Practice") {
                SettingRow("Setup") {
                    Button("Open") { showSetup(.welcome) }
                        .accessibilityLabel("Open Setup")
                }
                SettingRow("Sample answer", detail: "Try menu bar and Caps Lock feedback.") {
                    Button("Show Answer", action: model.showSampleAnswer)
                        .accessibilityLabel("Play Sample Answer")
                        .disabled(model.phase.busy)
                }
            }
            Section {
                shortcutRow(.pointer, title: "Answer question at pointer")
                shortcutRow(.region, title: "Select an area")
                SettingRow("Show last answer") {
                    Text(model.lastAnswerShortcutAvailable ? CaptureShortcut.lastAnswer.description : "Shortcut unavailable")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                SettingsDetail("These shortcuts work in any app.").frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    private var answers: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section("Answer Delivery") {
                SettingToggle("Show answers in the menu bar", detail: "Open the Cap menu to see the last answer at any time.",
                              isOn: $preferences.menuBarAnswer)
                SettingToggle("Automatically copy written answers",
                              detail: "Answers that need review stay in Cap. To undo a copy, use Restore Previous Clipboard.",
                              isOn: $preferences.autoCopy)
                SettingToggle("Show answers as notifications", detail: "Receive a notification when an answer is ready or a capture fails.",
                              isOn: $preferences.notifications)
                    .onChange(of: preferences.notifications) { _, enabled in
                        guard enabled else { return }
                        Task {
                            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
                            guard preferences.notifications else { return }
                            notificationIssue = granted ? nil : "Allow notifications for Cap in System Settings."
                            if !granted { preferences.notifications = false }
                        }
                    }
                if preferences.notifications {
                    Button("Send Test Notification", action: model.testAnswerNotification)
                }
                if let notificationIssue { SettingsDetail(notificationIssue) }
                Toggle("Show answers in a floating panel", isOn: $preferences.resultWindow)
            }
            Section {
                SettingRow("Alert sound") {
                    Button("Play Test Sound", action: model.testAnswerSound)
                }
                Toggle("Play a sound for answers", isOn: $preferences.sound)
                SettingToggle("Caps Lock light", detail: "One blink for A, two for B, three for C.",
                              isOn: $preferences.pulses)
            } header: {
                Text("Feedback")
            } footer: {
                SettingsDetail("Wait for the light to finish before typing. For uncertain answers, check the Cap menu.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                DisclosureGroup("Advanced") {
                    SettingRow("Blink length") {
                        Slider(value: $preferences.pulseOn, in: 100...900, step: 50)
                            .accessibilityLabel("Blink length")
                            .frame(width: 156)
                        Text("\(Int(preferences.pulseOn)) ms").monospacedDigit().foregroundStyle(.secondary)
                    }
                    SettingRow("Pause length") {
                        Slider(value: $preferences.pulseOff, in: 100...1000, step: 50)
                            .accessibilityLabel("Pause length")
                            .frame(width: 156)
                        Text("\(Int(preferences.pulseOff)) ms").monospacedDigit().foregroundStyle(.secondary)
                    }
                    SettingRow("Test") {
                        Button("Blink Twice", action: model.testPulses)
                    }
                    SettingRow("Light status", detail: model.pulseTestStatus) {
                        Button("Check Again", action: model.checkPulseHardware)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var capture: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section {
                SettingRow("Screen & System Audio Recording") {
                    if model.screenAuthorized { permissionOn }
                    else { Button("Open Settings…", action: CaptureService.requestAccess) }
                }
                SettingRow("Accessibility", detail: "Optional. Lets Cap read dropdown choices.") {
                    if AXIsProcessTrusted() { permissionOn }
                    else { Button("Open Settings…") { CaptureService.openSettings("Privacy_Accessibility") } }
                }
                if AXIsProcessTrusted() {
                    SettingRow("Dropdown reader", detail: model.dropdownTestStatus) {
                        Button("Test Dropdown Reader", action: model.testDropdownReader)
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Button("Troubleshoot…") { showSetup(.permissions) }
                    .buttonStyle(.link)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Privacy") {
                SettingToggle("Review local captures before answering",
                              detail: "Check or crop the image and edit recognized text.", isOn: $preferences.reviewCaptures)
                SettingsDetail(privacySummary)
                Button("Privacy Policy") { sheet = .privacy }.buttonStyle(.link)
            }
            Section {
                DisclosureGroup("Advanced") {
                    SettingToggle(model.selectedEndpoint == nil ? "Read text on this Mac" : "Also send the text on screen",
                                  detail: "Helps Cap read small print.", isOn: $preferences.ocr)
                    Picker("Screenshot size", selection: $preferences.imageSize) {
                        Text("Compact (1,200 px)").tag(1200)
                        Text("Standard (1,600 px)").tag(1600)
                        Text("Large (2,400 px)").tag(2400)
                    }
                    Picker("Screenshot quality", selection: $preferences.imageQuality) {
                        ForEach(ScreenshotQuality.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Include screenshot", isOn: $preferences.imageContext)
                    Toggle("Read open dropdown choices", isOn: $preferences.dropdowns)
                    shortcutRow(.window, title: "Analyze current window")
                    shortcutRow(.display, title: "Analyze full screen")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var history: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section {
                SettingToggle("Keep answer history", detail: "Only on this Mac.", isOn: $preferences.history)
            } footer: {
                SettingsDetail("Saving each answer’s steps can make answers a little slower.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Saved Answers") {
                if model.history.isEmpty {
                    Text(preferences.history ? "No saved answers yet." : "Turn on history to keep answers here.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.history) { item in
                        SettingRow(item.answer.summary.isEmpty ? item.answer.explanation : item.answer.summary, detail: item.source) {
                            Button("Open") { showAnswer(item.answer) }
                                .accessibilityLabel("Open Saved Answer")
                        }
                    }
                    Button("Clear History", role: .destructive) { clearHistory = true }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var providers: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section("Answer Service") {
                Picker("Provider", selection: $preferences.endpointID) {
                    Text("Ollama on this Mac").tag("")
                    ForEach(preferences.endpoints) { profile in Text(profile.name).tag(profile.id.uuidString) }
                }
                SettingRow("Custom endpoints") {
                    Button("Add Endpoint…") { sheet = .editor(nil) }
                    if let profile = model.selectedEndpoint {
                        Button("Edit Endpoint…") { sheet = .editor(profile) }
                    }
                }
                if let profile = model.selectedEndpoint {
                    LabeledContent("Model", value: profile.model)
                    SettingsDetail("Questions and enabled images go to the configured endpoint. Your provider may require an API key or charge for usage.")
                }
            }
            Section("On This Mac") {
                Picker("Model", selection: $preferences.model) {
                    Text("Automatic").tag("")
                    if !preferences.model.isEmpty && !model.models.contains(where: { $0.name == preferences.model }) {
                        Text(preferences.model + " (unavailable)").tag(preferences.model)
                    }
                    ForEach(model.models) { Text($0.name).tag($0.name) }
                }
                Toggle("Deep analysis", isOn: $preferences.deep)
                SettingRow("Installed models") {
                    Button("Refresh") { Task { await model.reconnect() } }.disabled(model.connecting)
                }
                if let error = model.connectionError { SettingsDetail(error) }
                SettingsDetail("Ollama runs locally without an account or API key.")
            }
        }
        .formStyle(.grouped)
    }

    private var about: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 52, height: 52)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cap").font(.title3.bold())
                        Text(versionLine).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                SettingRow("Diagnostic log", detail: "View the app version, permissions, and connection status.") {
                    Button("Open") { sheet = .diagnostics }.accessibilityLabel("Open Diagnostic Log")
                }
            } header: {
                Text("Support")
            } footer: {
                HStack(spacing: 16) {
                    Button("Privacy Policy") { sheet = .privacy }
                    Button("Help") { navigation.page = .guide }
                }
                .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
    }

    private var privacySummary: String {
        let start = "Cap captures the screen when you use a capture command. It doesn’t save screenshots."
        if model.selectedEndpoint == nil {
            return start + " Questions and any included images are processed by Ollama on this Mac."
        }
        return start + " Review and approve each capture before sending it to a remote endpoint."
    }

    private var versionLine: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(version) (\(build))"
    }

    private var diagnosticSummary: String {
        "Cap \(versionLine)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\nScreen recording: \(model.screenAuthorized ? "On" : "Off")\nProvider: \(model.providerLabel)\nStatus: \(model.phase.title)"
    }

    private var permissionOn: some View {
        Label {
            Text("On")
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }

    private func shortcutRow(_ mode: CaptureMode, title: String) -> some View {
        SettingRow(title, detail: model.shortcutConflicts.contains(mode) ? "This shortcut is already in use." : nil) {
            Button {
                sheet = .shortcut(mode)
            } label: {
                Text(model.shortcut(for: mode).description)
                    .monospaced()
                    .frame(width: 116)
            }
            .accessibilityLabel("Edit shortcut for \(title)")

        }
    }

    private static var loginItemRequested: Bool {
        let status = SMAppService.mainApp.status
        return status == .enabled || status == .requiresApproval
    }

    private func updateStartup(_ enabled: Bool) {
        defer { startup = Self.loginItemRequested }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            settingsError = enabled && SMAppService.mainApp.status == .requiresApproval
                ? "Approve Cap in Login Items in System Settings." : nil
        } catch {
            settingsError = error.localizedDescription
        }
    }
}

private struct SettingRow<Trailing: View>: View {
    let title: String
    let detail: String?
    let trailing: Trailing

    init(_ title: String, detail: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        LabeledContent {
            trailing
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { SettingsDetail(detail) }
            }
        }
    }
}

private struct SettingToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    init(_ title: String, detail: String, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                SettingsDetail(detail)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

private struct SettingsDetail: View {
    let value: String
    init(_ value: String) { self.value = value }

    var body: some View {
        Text(value).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct InformationSheet: View {
    let title: String
    let message: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}
