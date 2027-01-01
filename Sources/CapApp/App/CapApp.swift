import AppKit
#if CAP_UPDATES
import Sparkle
#endif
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
    #if CAP_UPDATES
    private lazy var updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    #endif
    private lazy var windows = CapWindows(model: model)
    private lazy var status = CapStatusMenu(model: model, windows: windows)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = self
        NSApp.mainMenu = makeMainMenu()
        NSApp.servicesProvider = self
        DraftQuestionIntent.open = { [weak self] text in
            guard let self, self.model.openDraft(text) else { return false }
            self.windows.showWorkspace()
            return true
        }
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

    // Services and Shortcuts only open a draft. Never submit external input.
    @objc func askCap(_ pasteboard: NSPasteboard, userData: String?,
                      error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), model.openDraft(text) else {
            error.pointee = "Finish your current question first, then select up to 32,000 characters."
            return
        }
        windows.showWorkspace()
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

    @objc private func openHistory() { windows.showSettings(at: .history) }
    @objc private func openGuide() { windows.showSettings(at: .guide) }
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
        #if CAP_UPDATES
        app.addItem(withTitle: "Check for Updates…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                    keyEquivalent: "").target = updater
        #endif
        let services = NSMenu(title: "Services")
        app.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = services
        NSApp.servicesMenu = services
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Cap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let file = NSMenu(title: "File")
        file.addItem(withTitle: "New Question", action: #selector(openQuestion), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Open Image…", action: #selector(openImage), keyEquivalent: "o").target = self
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let fileItem = NSMenuItem()
        fileItem.submenu = file
        main.addItem(fileItem)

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
        let history = capture.addItem(withTitle: "Answer History", action: #selector(openHistory), keyEquivalent: "y")
        history.target = self
        let helpItem = NSMenuItem()
        let help = NSMenu(title: "Help")
        help.addItem(withTitle: "Cap Help", action: #selector(openGuide), keyEquivalent: "?").target = self
        helpItem.submenu = help
        main.addItem(helpItem)
        return main
    }
}

extension CapDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(openQuestion), #selector(openImage): !model.phase.busy && model.phase != .reviewing
        default: true
        }
    }
}
