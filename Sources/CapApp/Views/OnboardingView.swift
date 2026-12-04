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

            Divider()
            HStack(spacing: 10) {
                Text("Step \(navigation.step.rawValue + 1) of \(SetupStep.allCases.count)")
                    .foregroundStyle(.secondary)
                Spacer()
                controls
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    private var welcomeContent: some View {
        VStack(alignment: .leading, spacing: 19) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            heading("Welcome to Cap", "Answer a question on your screen from the menu bar.")
            VStack(alignment: .leading, spacing: 14) {
                Label("Point at a question and press \(model.shortcut(for: .pointer).description).",
                      systemImage: "cursorarrow")
                Label("Check the Cap menu or watch the Caps Lock light.",
                      systemImage: "capslock")
                Label("Paste written answers with ⌘V.", systemImage: "document.on.clipboard")
            }
            .labelStyle(.titleAndIcon)
        }
    }

    private var localContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            heading("Choose how Cap answers", "Use Ollama on this Mac for free, with no account. You can add a custom endpoint in Models.")
            if let local = model.selectedModel {
                Label(local.name, systemImage: "checkmark.circle")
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
            heading("Screen Recording", "Cap takes a screenshot when you use a capture command. It doesn’t record audio.")
            if model.screenAuthorized {
                Label("Screen & System Audio Recording is on.", systemImage: "checkmark.circle")
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Turn on Cap in Screen & System Audio Recording.", systemImage: "1.circle")
                    Label("If macOS asks, choose Quit & Reopen.", systemImage: "2.circle")
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var practiceContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Try a sample question", "Point at the question and press \(model.shortcut(for: .pointer).description), or choose Show Sample Answer.")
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
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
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
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(message).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var controls: some View {
        switch navigation.step {
        case .welcome:
            Button("Set Up Later") { onFinish(false) }
            next("Get Started") { move(.localAI) }
        case .localAI:
            Button("Back") { move(.welcome) }
            next("Continue") { move(.permissions) }
        case .permissions:
            Button("Back") { move(.localAI) }
            if model.screenAuthorized {
                next("Continue") { move(.practice) }
            } else {
                Button("Continue Without Access") { move(.practice) }
                next("Open System Settings", action: CaptureService.requestAccess)
            }
        case .practice:
            Button("Back") { move(.permissions) }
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

    private func move(_ step: SetupStep) {
        model.refreshPermission()
        navigation.step = step
    }
}
