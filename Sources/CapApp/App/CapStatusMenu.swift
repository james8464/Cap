import AppKit
import Observation

@MainActor
final class CapStatusMenu: NSObject, NSMenuDelegate {
    private let model: WorkspaceModel
    private let windows: CapWindows
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?

    init(model: WorkspaceModel, windows: CapWindows) {
        self.model = model
        self.windows = windows
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Cap"
        item.isVisible = true
        item.menu = menu
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem = item
        menuNeedsUpdate(menu)
        refreshButton()
    }

    var isIconVisible: Bool? {
        guard NSMenu.menuBarVisible() else { return nil }
        guard let window = statusItem?.button?.window else { return false }
        return NSScreen.screens.contains { $0.frame.intersects(window.frame) }
            && window.occlusionState.contains(.visible)
    }

    func windowPicker() -> NSMenuItem {
        let item = NSMenuItem(title: "Choose a Window", action: nil, keyEquivalent: "")
        let picker = NSMenu()
        picker.autoenablesItems = false
        picker.delegate = self
        item.image = symbol("macwindow.on.rectangle")
        item.submenu = picker
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu !== self.menu {
            menu.removeAllItems()
            guard !model.phase.busy, model.phase != .reviewing else {
                action("Finish the current capture first", in: menu, enabled: false) {}
                return
            }
            guard CaptureService.authorized else {
                action("Enable Screen Recording…", in: menu, handler: CaptureService.requestAccess)
                return
            }
            for window in CaptureService.windowChoices() {
                action(window.title, in: menu) { [weak self] in
                    self?.model.capture(.window, window: window)
                }
            }
            if menu.items.isEmpty { action("No visible windows with titles", in: menu, enabled: false) {} }
            return
        }
        model.refreshPermission()
        menu.removeAllItems()

        if model.phase.busy {
            heading(model.phase.title)
            action(model.phase == .analyzing ? "Cancel Analysis" : "Cancel Capture", icon: "xmark.circle", handler: model.cancel)
            menu.addItem(.separator())
        } else if model.phase == .reviewing {
            action("Review Capture…", icon: "viewfinder") { [weak self] in self?.windows.showWorkspace() }
            action("Discard Capture", icon: "trash", handler: model.cancel)
            menu.addItem(.separator())
        } else if let error = model.error {
            heading(error)
            if model.needsCapturePermission {
                action("Review Screen Recording…") { [weak self] in self?.windows.showSetup(at: .permissions) }
            } else {
                action("Review Models…") { [weak self] in self?.windows.showSettings(at: .ai) }
            }
            menu.addItem(.separator())
        } else if let answer = model.answer {
            let title = model.isSampleAnswer ? "Sample Answer" : "Current Answer"
            heading(model.answerPreview(limit: 48).map { title + "  " + $0 } ?? title)
            let read = action("Read Full Answer", icon: "text.bubble") { [weak self] in self?.windows.showAnswer(answer) }
            if answer != model.lastAnswer {
                action("Copy Answer", enabled: !answer.clipboardText.isEmpty, handler: model.copyAnswer)
            } else {
                assignRecallShortcut(to: read)
            }
            if answer.requiresReview { heading("Review needed") }
            if let status = model.pulseStatus { heading(status) }
            if model.canRetrySignal && model.preferences.pulses {
                action("Retry Caps Lock Signal", handler: model.retrySignal)
            }
            if model.captureDraft != nil { action("Edit Capture & Retry…", handler: model.editCapture) }
            menu.addItem(.separator())
        }

        if let last = model.lastAnswer {
            if model.phase != .done || model.answer != last {
                assignRecallShortcut(to: action("Show Last Answer", icon: "text.bubble", handler: model.showLastAnswer))
            }
            action(model.didCopy(last) ? "Copy Last Answer Again" : "Copy Last Answer",
                   enabled: !last.clipboardText.isEmpty, handler: model.copyLastAnswer)
            if model.didCopy(last) { heading("Copied") }
            if !model.canRestoreClipboard { menu.addItem(.separator()) }
        }
        if model.canRestoreClipboard {
            action("Restore Previous Clipboard", handler: model.restoreClipboard)
            menu.addItem(.separator())
        }

        for mode in CaptureMode.menuOrder {
            captureItem(mode)
        }
        let more = NSMenu()
        more.autoenablesItems = false
        captureItem(.window, in: more)
        more.addItem(windowPicker())
        captureItem(.display, in: more)
        let moreItem = NSMenuItem(title: "More Capture Options", action: nil, keyEquivalent: "")
        more.addItem(.separator())
        action("Capture & Privacy…", in: more, icon: "hand.raised") { [weak self] in
            self?.windows.showSettings(at: .capture)
        }
        moreItem.image = symbol("ellipsis.circle")
        moreItem.submenu = more
        menu.addItem(moreItem)
        if !model.screenAuthorized {
            action("Enable Screen Recording…") { [weak self] in self?.windows.showSetup(at: .permissions) }
        }
        menu.addItem(.separator())

        let canStart = !model.phase.busy && model.phase != .reviewing
        action("Ask a Question…", key: "n", icon: "square.and.pencil", enabled: canStart) { [weak self] in
            self?.windows.showQuestion()
        }
        action("Open Question Image…", key: "o", icon: "photo", enabled: canStart) { [weak self] in
            self?.windows.openImage()
        }
        if model.preferences.history || !model.history.isEmpty {
            action("Answer History…", icon: "clock") { [weak self] in self?.windows.showSettings(at: .history) }
        }
        menu.addItem(.separator())

        action("Settings…", key: ",", icon: "gearshape") { [weak self] in self?.windows.showSettings() }
        let help = NSMenu()
        help.autoenablesItems = false
        action("How Cap Works", in: help) { [weak self] in self?.windows.showSettings(at: .guide) }
        action("Practice Question", in: help) { [weak self] in self?.windows.showSetup(at: .practice) }
        action("Fix Permissions", in: help) { [weak self] in self?.windows.showSetup(at: .permissions) }
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpItem.submenu = help
        menu.addItem(helpItem)
        menu.addItem(.separator())
        action("Quit Cap", key: "q") { NSApp.terminate(nil) }
    }

    private func captureItem(_ mode: CaptureMode, in submenu: NSMenu? = nil) {
        let icon = switch mode {
        case .pointer: "cursorarrow.rays"
        case .region: "viewfinder"
        case .window: "macwindow"
        case .display: "display"
        }
        let canCapture = !model.phase.busy && model.phase != .reviewing
        let item = action(mode.title, in: submenu, icon: icon, enabled: canCapture) { [weak self] in
            self?.model.capture(mode)
        }
        let shortcut = model.shortcut(for: mode)
        item.keyEquivalent = shortcut.key
        item.keyEquivalentModifierMask = shortcut.menuModifiers
    }

    private func assignRecallShortcut(to item: NSMenuItem) {
        guard model.lastAnswerShortcutAvailable else { return }
        item.keyEquivalent = CaptureShortcut.lastAnswer.key
        item.keyEquivalentModifierMask = CaptureShortcut.lastAnswer.menuModifiers
    }

    private func refreshButton() {
        withObservationTracking {
            let symbol = model.menuIcon
            let preview = model.menuBarPreview
            let status = if model.phase.busy || model.phase == .failed || model.phase == .reviewing {
                model.phase.title
            } else if model.phase == .done, model.answer?.requiresReview == true {
                "Review answer"
            } else {
                preview
            }
            if let button = statusItem?.button {
                let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Cap")
                image?.isTemplate = true
                button.image = image
                button.imagePosition = .imageLeft
                button.title = preview.map { " " + $0 } ?? ""
                button.toolTip = status.map { "Cap · " + $0 } ?? "Cap"
                button.setAccessibilityLabel(button.toolTip)
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.refreshButton() }
        }
    }

    private func heading(_ title: String) {
        let line = title.replacingOccurrences(of: "\n", with: " ")
        let short = line.count > 70 ? String(line.prefix(69)) + "…" : line
        let item = NSMenuItem(title: short, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    @discardableResult
    private func action(_ title: String, in targetMenu: NSMenu? = nil, key: String = "",
                        icon: String? = nil, enabled: Bool = true, handler: @escaping () -> Void) -> NSMenuItem {
        let item = ActionItem(title: title, action: #selector(ActionItem.run), keyEquivalent: key)
        if let icon { item.image = symbol(icon) }
        item.handler = handler
        item.target = item
        item.isEnabled = enabled
        (targetMenu ?? menu).addItem(item)
        return item
    }
}

@MainActor
private final class ActionItem: NSMenuItem {
    var handler: (() -> Void)?

    @objc func run() {
        // Leave menu tracking before showing a window or starting a screen capture.
        Task { @MainActor in handler?() }
    }
}
