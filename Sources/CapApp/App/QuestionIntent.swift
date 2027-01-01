import AppIntents

struct DraftQuestionIntent: AppIntent {
    static var title: LocalizedStringResource = "Draft Question"
    static var description = IntentDescription("Open selected text in Cap for review. You choose when to answer.")
    static var openAppWhenRun = true
    @Parameter(title: "Question") var question: String

    @MainActor static var open: ((String) -> Bool)?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard Self.open?(question) == true else {
            return .result(dialog: "Finish the current question and provide up to 32,000 characters.")
        }
        return .result(dialog: "Your question is ready for review.")
    }
}

struct CapShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DraftQuestionIntent(), phrases: ["Draft a question in \(.applicationName)"],
                    shortTitle: "Draft Question", systemImageName: "square.and.pencil")
    }
}
