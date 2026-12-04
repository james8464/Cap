import AppKit
import Carbon
import SwiftUI

struct ShortcutEditor: View {
    let model: WorkspaceModel
    let mode: CaptureMode
    @Environment(\.dismiss) private var dismiss
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Change Shortcut").font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            LabeledContent(mode.title, value: model.shortcut(for: mode).description)
            Text("Press the new key combination, or press Esc to cancel.")
                .foregroundStyle(.secondary)
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            HStack {
                Button("Restore Default") { save(nil) }
                Spacer()
                Button("Cancel") { dismiss() }
            }
        }
        .padding(22)
        .frame(width: 390)
        .onAppear(perform: start)
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            model.registerShortcuts()
        }
    }

    private func start() {
        model.pauseShortcuts()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Leave settings shortcuts and other windows alone while the sheet is inactive.
            guard event.window?.isSheet == true else { return event }
            if event.keyCode == kVK_Escape {
                dismiss()
            } else if let shortcut = CaptureShortcut(event: event) {
                save(shortcut)
            } else {
                problem = "Choose Control, Option, or Command with a letter, number, or symbol."
            }
            return nil
        }
    }

    private func save(_ shortcut: CaptureShortcut?) {
        if model.editShortcut(mode, to: shortcut) { dismiss() }
        else {
            model.pauseShortcuts()
            problem = "Those keys are already in use. Try a different combination."
        }
    }
}
