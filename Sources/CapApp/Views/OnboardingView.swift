import Observation
import SwiftUI

enum SetupStep {
    case welcome, localAI, permissions, practice
}

@MainActor
@Observable
final class SetupNavigation {
    private var path: [SetupStep] = [.welcome]
    var step: SetupStep { path.last ?? .welcome }
    var canGoBack: Bool { path.count > 1 }

    func start(at step: SetupStep) {
        path = [step]
        hasPracticed = false
    }

    func back() {
        if canGoBack { path.removeLast() }
    }

    func advance(to step: SetupStep) {
        path.append(step)
    }

    var hasPracticed = false
}

struct OnboardingView: View {
    let model: WorkspaceModel
    let navigation: SetupNavigation
    var onPractice: () -> Void
    var readAnswer: () -> Void
    var onFinish: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch navigation.step {
                    case .welcome: welcomeContent
                    case .localAI: localContent
                    case .permissions: permissionsContent
                    case .practice: practiceContent
                    }
                }
                .frame(maxWidth: 430, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity)
                .id(navigation.step)
            }

            WindowActionBar {
                if navigation.canGoBack {
                    Button("Back", action: navigation.back)
                }
                if navigation.step == .welcome {
                    Button("Set Up…") { move(.localAI) }
                }
                Spacer()
                controls
            }
        }
    }

    private var welcomeContent: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 82, height: 82)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Welcome to Cap")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Ask about what’s on your screen.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                shortcut("Question at pointer", mode: .pointer)
                Divider()
                shortcut("Select an area", mode: .region)
            }
            .frame(maxWidth: 290)
            Text("Open Cap in the menu bar to type a question, choose an image, or read your last answer.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 310)
        }
        .frame(maxWidth: .infinity)
    }

    private func shortcut(_ title: String, mode: CaptureMode) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(model.shortcut(for: mode).description)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var localContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            heading("Choose a Model", "Run Ollama on this Mac without an account. If you already use another provider, add it later in Models.")
            if let local = model.selectedModel {
                Label(local.name, systemImage: "checkmark.circle")
                Text("For faster replies, turn off Deep analysis in Models. Keep screenshots enabled for diagrams and small answer labels.")
                    .foregroundStyle(.secondary)
            } else if !model.models.isEmpty {
                Button("Use an installed model automatically") { model.preferences.model = "" }
            } else if model.connecting {
                HStack(spacing: 9) {
                    ProgressView().controlSize(.small)
                    Text("Looking for local models…")
                }
                .accessibilityElement(children: .combine)
            } else {
                Text("Install Ollama, download a local model, and leave Ollama running. You can continue to the example while it downloads.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Link("Get Ollama…", destination: URL(string: "https://ollama.com/download/mac")!)
                    Button("Check Again") { Task { await model.reconnect() } }
                }
            }
        }
    }

    private var permissionsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Screen Recording", "Only screen captures need this permission. You can type questions or open images without it. Cap never records audio.")
            if model.screenAuthorized {
                Label("Screen & System Audio Recording is on.", systemImage: "checkmark.circle")
            } else {
                Text("Turn on Cap in Screen & System Audio Recording. If macOS asks, choose Quit & Reopen.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var practiceContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Try a Question", "Point at the question and press \(model.shortcut(for: .pointer).description), or choose Show Sample Answer.")
            VStack(alignment: .leading, spacing: 9) {
                Text("Which is the largest ocean on Earth?")
                    .font(.headline)
                sampleChoice("A", "Atlantic Ocean")
                sampleChoice("B", "Pacific Ocean", answered: navigation.hasPracticed)
                sampleChoice("C", "Indian Ocean")
                sampleChoice("D", "Arctic Ocean")
            }
            .padding(.vertical, 8)
            if navigation.hasPracticed {
                HStack {
                    Label("B · Pacific Ocean", systemImage: "checkmark.circle")
                    Spacer()
                    Button("Read Full Answer", action: readAnswer)
                }
            }
        }
    }

    private func sampleChoice(_ letter: String, _ option: String, answered: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(letter)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
            Text(option).fontWeight(answered ? .semibold : .regular)
            if answered {
                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(answered ? .isSelected : [])
    }

    private func heading(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(message).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var controls: some View {
        switch navigation.step {
        case .welcome:
            Button("Try a Sample") { move(.practice) }
            next("New Question") { onFinish(true) }
        case .localAI:
            next("Continue") { move(.permissions) }
        case .permissions:
            if model.screenAuthorized {
                next("Continue") { move(.practice) }
            } else {
                Button("Continue Without Access") { move(.practice) }
                next("Open System Settings", action: CaptureService.requestAccess)
            }
        case .practice:
            if navigation.hasPracticed {
                next("Done") { onFinish(false) }
            } else {
                Button("Skip") { onFinish(false) }
                next("Show Sample Answer", action: onPractice)
            }
        }
    }

    private func next(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }

    private func move(_ step: SetupStep) {
        model.refreshPermission()
        navigation.advance(to: step)
    }
}
