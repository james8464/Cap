import AppKit
import UserNotifications

@main
enum CapApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = CapDelegate()
        app.delegate = delegate
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
private final class CapDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let model = WorkspaceModel()
    private lazy var windows = CapWindows(model: model)
    private lazy var status = CapStatusMenu(model: model, windows: windows)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = self
        NSApp.mainMenu = makeMainMenu()
        status.install()
        model.onReveal = { [weak self] in
            guard let self else { return }
            if self.model.needsCapturePermission { self.windows.showSetup(at: .permissions) }
            else if self.model.preferences.resultWindow || self.status.isIconVisible == false {
                self.windows.showFloatingAnswer()
            }
        }
        model.onReview = { [weak self] in self?.windows.showWorkspace() }
        model.onShowAnswer = { [weak self] answer in self?.windows.showAnswer(answer) }
        model.onPracticeShortcut = { [weak self] in self?.windows.runSetupPractice() ?? false }
        Task { await model.start() }
        if !model.preferences.completedSetup { windows.showSetup(at: .welcome) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completion([.banner, .list])
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        if model.preferences.completedSetup { windows.showSettings() }
        else { windows.showSetup(at: .welcome) }
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.finish()
    }

    @objc private func openSettings() { windows.showSettings() }
    @objc private func openImage() { windows.openImage() }
    @objc private func openQuestion() { windows.showQuestion() }
    @objc private func showLastAnswer() { model.showLastAnswer() }

    @objc private func capture(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let mode = CaptureMode(rawValue: value) else { return }
        Task { @MainActor in model.capture(mode) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            if item.action == #selector(showLastAnswer) {
                item.isEnabled = model.lastAnswer != nil
                continue
            }
            guard let value = item.representedObject as? String, let mode = CaptureMode(rawValue: value) else { continue }
            let shortcut = model.shortcut(for: mode)
            item.keyEquivalent = shortcut.key
            item.keyEquivalentModifierMask = shortcut.menuModifiers
            item.isEnabled = !model.phase.busy && model.phase != .reviewing
        }
    }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu(title: "Cap")
        let settings = app.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        let question = app.addItem(withTitle: "Ask a Question…", action: #selector(openQuestion), keyEquivalent: "n")
        question.target = self
        let image = app.addItem(withTitle: "Open Question Image…", action: #selector(openImage), keyEquivalent: "o")
        image.target = self
        app.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Cap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let captureItem = NSMenuItem()
        let capture = NSMenu(title: "Capture")
        capture.delegate = self
        capture.autoenablesItems = false
        for mode in [CaptureMode.pointer, .region, .window, .display] {
            let item = capture.addItem(withTitle: mode.title, action: #selector(self.capture(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.target = self
            if mode == .window { capture.addItem(status.windowPicker()) }
        }
        capture.addItem(.separator())
        let last = capture.addItem(withTitle: "Show Last Answer", action: #selector(showLastAnswer),
                                   keyEquivalent: CaptureShortcut.lastAnswer.key)
        last.keyEquivalentModifierMask = CaptureShortcut.lastAnswer.menuModifiers
        last.target = self
        captureItem.submenu = capture
        main.addItem(captureItem)
        return main
    }
}
