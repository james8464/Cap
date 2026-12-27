import Observation
import SwiftUI

enum SetupStep: Int, CaseIterable {
    case welcome, localAI, permissions, practice
}

@MainActor
@Observable
final class SetupNavigation {
    var step: SetupStep = .welcome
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
                if navigation.step != .welcome {
                    Button("Back", action: previousStep)
                }
                Text("\(navigation.step.rawValue + 1) of \(SetupStep.allCases.count)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Step \(navigation.step.rawValue + 1) of \(SetupStep.allCases.count)")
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
            VStack(alignment: .leading, spacing: 12) {
                setupFeature("Capture a question", detail: "Point at it and press \(model.shortcut(for: .pointer).description).",
                             symbol: "viewfinder")
                setupFeature("Get the answer", detail: "Check the menu bar, paste a written answer, or watch Caps Lock.",
                             symbol: "text.bubble")
            }
            .frame(maxWidth: 322)
        }
        .frame(maxWidth: .infinity)
    }

    private func setupFeature(_ title: String, detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 30)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.separator).allowsHitTesting(false) }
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
            Text(title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(message).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var controls: some View {
        switch navigation.step {
        case .welcome:
            Button("Set Up Later") { onFinish(false) }
            next("Get Started") { move(.localAI) }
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
                next("Done") { onFinish(true) }
            } else {
                Button("Skip") { onFinish(true) }
                next("Show Sample Answer", action: onPractice)
            }
        }
    }

    private func next(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
    }

    private func previousStep() {
        if let step = SetupStep(rawValue: navigation.step.rawValue - 1) { move(step) }
    }

    private func move(_ step: SetupStep) {
        model.refreshPermission()
        navigation.step = step
    }
}
