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
    var toolbarID: NSToolbarItem.Identifier { .init("Cap.Settings." + String(describing: self)) }
    var toolbarTitle: String {
        switch self {
        case .guide: "Guide"
        case .capture: "Capture"
        default: rawValue
        }
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let terms: String
        switch self {
        case .general: terms = "startup login shortcut keyboard setup permission sample"
        case .guide: terms = "help example practice question calculator compare count"
        case .answers: terms = "clipboard copy paste notification sound caps lock blink light floating panel"
        case .capture: terms = "permission screen recording accessibility image quality screenshot OCR dropdown text app details context controls review"
        case .history: terms = "saved answers delete clear search"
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
    var search = ""
}

struct CapSettings: View {
    @Bindable var model: WorkspaceModel
    @Bindable var navigation: SettingsNavigation
    var showSetup: (SetupStep) -> Void
    var showAnswer: (Answer) -> Void
    var showPage: (SettingsPage) -> Void
    @State private var clearHistory = false
    @State private var historyQuery = ""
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
        Group {
            if navigation.search.isEmpty {
                content(navigation.page)
                    .id(navigation.page)
            } else {
                searchResults
            }
        }
        .frame(minWidth: 620, minHeight: 420)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            startup = Self.loginItemRequested
            if SMAppService.mainApp.status == .enabled { settingsError = nil }
        }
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

    private var searchResults: some View {
        let pages = SettingsPage.allCases.filter { $0.matches(navigation.search) }
        return Group {
            if pages.isEmpty {
                ContentUnavailableView.search(text: navigation.search)
            } else {
                List(pages) { page in
                    Button { showPage(page) } label: {
                        HStack {
                            Label(page.rawValue, systemImage: page.symbol)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.inset)
            }
        }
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
            Section("Setup") {
                SettingRow("Answer service", detail: model.providerLabel) {
                    Button("Models…") { showPage(.ai) }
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
                SettingRow("Setup assistant") {
                    Button("Open Setup") { showSetup(.welcome) }
                        .accessibilityLabel("Open Setup")
                }
                SettingRow("Sample answer", detail: "Try menu bar and Caps Lock feedback.") {
                    Button("Show Answer") { model.showSampleAnswer(reveal: true) }
                        .disabled(model.phase.busy || model.phase == .reviewing)
                        .accessibilityLabel("Play Sample Answer")
                }
            }
            Section {
                shortcutRow(.pointer, title: "Answer question at pointer")
                shortcutRow(.region, title: "Select an area")
                shortcutRow(.window, title: "Analyze current window")
                shortcutRow(.display, title: "Analyze full screen")
                SettingRow("Show last answer") {
                    Text(model.lastAnswerShortcutAvailable ? CaptureShortcut.lastAnswer.description : "Shortcut unavailable")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                VStack(alignment: .leading) {
                    if !model.shortcutConflicts.isEmpty || !model.lastAnswerShortcutAvailable {
                        Button("Retry Shortcut Registration") { model.registerShortcuts() }
                    }
                    SettingsDetail(model.shortcutStatus ?? "These shortcuts work in any app.")
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .controlSize(.regular)
    }

    private var answers: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section("Delivery") {
                SettingToggle("Show answers in the menu bar", detail: "Show a short preview next to the Cap icon.",
                              isOn: $preferences.menuBarAnswer)
                SettingToggle("Automatically copy written answers",
                              detail: "Use Restore Previous Clipboard to undo a copy.",
                              isOn: $preferences.autoCopy)
                SettingToggle("Show answers as notifications", detail: "Get a notification when an answer is ready or a capture fails.",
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
                Text("Sound & Caps Lock")
            } footer: {
                SettingsDetail("Wait for the light to finish before typing.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                DisclosureGroup("Caps Lock Timing") {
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
        .controlSize(.regular)
    }

    private var capture: some View {
        @Bindable var preferences = model.preferences
        return Form {
            Section("Permissions") {
                SettingRow("Screen Recording", detail: "Required for screenshots.") {
                    if model.screenAuthorized { permissionOn }
                    else { Button("Allow Screen Recording…", action: CaptureService.requestAccess) }
                }
                SettingRow("Accessibility", detail: "Optional for app details and dropdown choices.") {
                    if model.accessibilityAuthorized { permissionOn }
                    else {
                        Button("Allow Accessibility…") { CaptureService.openSettings("Privacy_Accessibility") }
                    }
                }
            }
            Section {
                SettingToggle("Read app details", detail: "Use visible text, control labels and selection states from the window under the pointer or center of your capture.",
                              isOn: $preferences.screenContext)
                    .accessibilityIdentifier("settings.screenContext")
                if (preferences.screenContext || preferences.dropdowns) && !model.accessibilityAuthorized {
                    Label("Allow Accessibility above to use these readers.", systemImage: "lock")
                        .foregroundStyle(.secondary).font(.callout)
                }

                SettingToggle("Read open dropdown choices", detail: "Adds the available choices when you answer a question at the pointer.",
                              isOn: $preferences.dropdowns)
                dropdownTestControls
            } header: {
                Text("App Content")
            } footer: {
                SettingsDetail("Cap reads app details only when you capture. If the app doesn’t expose them, Cap uses the image and any recognized text.")
            }
            Section("Captures") {
                SettingToggle("Review local captures before answering",
                              detail: "Check or crop the image and edit recognized text.", isOn: $preferences.reviewCaptures)
                SettingToggle("Recognize text on this Mac", detail: "Read text in screenshots and imported images with Apple Vision.",
                              isOn: $preferences.ocr)
                Toggle("Include screenshot", isOn: $preferences.imageContext)
                if !preferences.imageContext && !preferences.ocr && !(preferences.screenContext && model.accessibilityAuthorized) {
                    SettingsDetail("Enter the question during review when no text or image is included.")
                }
                DisclosureGroup("Image Options") {
                    Picker("Screenshot size", selection: $preferences.imageSize) {
                        Text("Compact (1,200 px)").tag(1200)
                        Text("Standard (1,600 px)").tag(1600)
                        Text("Large (2,400 px)").tag(2400)
                    }
                    Picker("Screenshot quality", selection: $preferences.imageQuality) {
                        ForEach(ScreenshotQuality.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }
                .disabled(!preferences.imageContext)
            }
            Section("Privacy") {
                SettingsDetail(privacySummary)
                HStack(spacing: 16) {
                    Button("Privacy Policy") { sheet = .privacy }
                    Button("Troubleshoot Permissions…") { showSetup(.permissions) }
                }
                .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .controlSize(.regular)
    }

    private func dropdownTestButton(_ title: String) -> some View {
        Menu {
            Section("Test in") {
                ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular },
                        id: \.processIdentifier) { app in
                    if let name = app.localizedName {
                        Button(name) { model.testDropdownReader(in: app) }
                    }
                }
            }
        } label: {
            Text(title)
        } primaryAction: {
            model.testDropdownReader()
        }
        .fixedSize()
        .disabled(!model.accessibilityAuthorized)
    }

    @ViewBuilder private var dropdownTestControls: some View {
        switch model.dropdownTestState {
        case .idle:
            SettingRow("Test an open dropdown") {
                dropdownTestButton("Test Dropdown Reader")
            }
        case .waiting(let deadline, let app):
            SettingRow("Open a dropdown in \(app ?? "another app")", detail: "Leave it open until the countdown ends.") {
                Button("Stop Test", action: model.stopDropdownTest)
            }
            ProgressView(timerInterval: deadline.addingTimeInterval(-8)...deadline, countsDown: true)
                .labelsHidden()
                .accessibilityLabel("Time left to open a dropdown")
        case .finished(let app, let options):
            let optionCount = options.count == 1 ? "1 option" : "\(options.count) options"
            SettingRow(options.isEmpty ? "No open dropdown found" : "\(optionCount) in \(app)",
                       detail: options.isEmpty ? "Checked \(app). Choose an app from the test menu and leave its dropdown open." : nil) {
                dropdownTestButton("Test Again")
            }
            if !options.isEmpty {
                DisclosureGroup("Available Choices") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(options.enumerated()), id: \.offset) { index, choice in
                            Text("\(index + 1). \(choice)").textSelection(.enabled)
                        }
                    }
                    .padding(.top, 6)
                }
            }
        case .failed(let reason):
            SettingRow("Couldn’t test the dropdown reader", detail: reason) {
                dropdownTestButton("Test Again")
            }
        }
    }

    private var history: some View {
        @Bindable var preferences = model.preferences
        let matches = model.history.filter { $0.matches(historyQuery) }
        return Form {
            Section {
                SettingToggle("Keep answer history", detail: "Save up to 50 answers and question previews on this Mac.",
                              isOn: $preferences.history)
            }
            Section("Saved Answers") {
                if model.history.isEmpty {
                    ContentUnavailableView("No Saved Answers", systemImage: "clock",
                        description: Text(preferences.history ? "Your next answer will appear here." : "Turn on history to save answers."))
                } else {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("Search questions, answers and models", text: $historyQuery)
                            .textFieldStyle(.plain)
                            .accessibilityIdentifier("history.search")
                        if !historyQuery.isEmpty {
                            Button("Clear Search", systemImage: "xmark.circle.fill") { historyQuery = "" }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                        }
                    }
                    if matches.isEmpty {
                        ContentUnavailableView.search(text: historyQuery)
                    }
                    ForEach(matches) { item in
                        HStack(spacing: 10) {
                            Button { showAnswer(item.answer) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.answer.summary.isEmpty ? item.answer.explanation : item.answer.summary)
                                        .fontWeight(.medium).lineLimit(2)
                                    Text(item.source).foregroundStyle(.secondary).lineLimit(2)
                                    Text(item.created.formatted(date: .abbreviated, time: .shortened) + " · " + item.answer.model)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Open saved answer")
                            Menu {
                                Button("Open Answer") { showAnswer(item.answer) }
                                Button("Copy Answer") { model.copy(item.answer) }.disabled(item.answer.clipboardText.isEmpty)
                                Divider()
                                Button("Delete Answer", role: .destructive) { model.deleteHistoryEntry(item) }
                            } label: {
                                Label("Answer Actions", systemImage: "ellipsis.circle")
                            }
                            .labelStyle(.iconOnly)
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                        .padding(.vertical, 3)
                    }
                    Button("Clear History…", role: .destructive) { clearHistory = true }
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.history.isEmpty) { _, empty in if empty { historyQuery = "" } }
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
                    if (try? profile.requiresCaptureReview()) != false {
                        SettingsDetail("You’ll review each capture before it goes to this provider.")
                    }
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
                if preferences.model.isEmpty, let chosen = model.selectedModel {
                    SettingsDetail("Automatic uses " + chosen.name + ". Turn off Deep analysis to favor speed.")
                } else if !preferences.model.isEmpty && model.selectedModel == nil && !model.connecting {
                    Button("Use Automatic Selection") { preferences.model = "" }
                }
                SettingRow("Installed models") {
                    Button("Refresh") { Task { await model.reconnect() } }.disabled(model.connecting)
                }
                if let error = model.connectionError { SettingsDetail(error) }
                SettingsDetail("Ollama runs locally without an account or API key.")
            }
        }
        .formStyle(.grouped)
        .controlSize(.regular)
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
                    Button("Help") { showPage(.guide) }
                }
                .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .controlSize(.regular)
    }

    private var privacySummary: String {
        let start = "Cap takes one screenshot per capture and keeps it in memory. Optional Accessibility readers can add app details and open dropdown choices. Cropping removes both."
        guard let endpoint = model.selectedEndpoint else {
            return start + " Questions and any included images are processed by Ollama on this Mac."
        }
        if (try? endpoint.requiresCaptureReview()) == false {
            return start + " Cap sends questions to the endpoint configured on this Mac."
        }
        return start + " Review and approve each capture before sending it to a remote endpoint."
    }

    private var versionLine: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(version) (\(build))"
    }

    private var diagnosticSummary: String {
        "Cap \(versionLine)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\nScreen recording: \(model.screenAuthorized ? "On" : "Off")\nAccessibility: \(model.accessibilityAuthorized ? "On" : "Off")\nApp details: \(model.preferences.screenContext ? "On" : "Off")\nProvider: \(model.providerLabel)\nStatus: \(model.phase.title)"
    }

    private var permissionOn: some View {
        Label("Allowed", systemImage: "checkmark.circle")
            .foregroundStyle(.secondary)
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
