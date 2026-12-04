import AppKit
import CapCore
import SwiftUI

@MainActor
final class CapWindows: NSObject, NSToolbarDelegate {
    private let model: WorkspaceModel
    private let navigation = SettingsNavigation()
    private let setup = SetupNavigation()
    private var settings: NSWindow?
    private var welcome: NSWindow?
    private var detail: NSWindow?
    private var displayedAnswer: Answer?
    private var workspace: NSWindow?
    private var floating: NSPanel?

    init(model: WorkspaceModel) {
        self.model = model
    }

    func showSettings(at page: SettingsPage = .general) {
        navigation.page = page
        if settings == nil {
            settings = makeWindow(
                page.rawValue, size: CGSize(width: 765, height: 585), autosave: "CapSettings",
                content: CapSettings(model: model, navigation: navigation, showSetup: { [weak self] step in
                    self?.showSetup(at: step)
                }, showAnswer: { [weak self] answer in self?.showAnswer(answer) }, updateTitle: { [weak self] title in
                    self?.settings?.title = title
                })
            )
        }
        settings?.title = page.rawValue
        show(settings)
    }

    func showSetup(at step: SetupStep) {
        setup.step = step
        setup.hasPracticed = false
        if welcome == nil {
            let window = makeWindow(
                "Cap Setup", size: CGSize(width: 500, height: 398),
                style: [.titled, .closable, .miniaturizable, .resizable],
                content: OnboardingView(model: model, navigation: setup, onPractice: { [weak self] in
                    _ = self?.runSetupPractice()
                }, readAnswer: { [weak self] in
                    guard let self, let answer = self.model.answer else { return }
                    self.showAnswer(answer)
                }, onFinish: { [weak self] completed in
                    guard let self else { return }
                    self.model.preferences.completedSetup = true
                    self.welcome?.close()
                    if completed { self.showSettings() }
                })
            )
            welcome = window
        }
        show(welcome)
    }

    @discardableResult
    func runSetupPractice() -> Bool {
        guard welcome?.isKeyWindow == true, setup.step == .practice, !model.phase.busy else { return false }
        setup.hasPracticed = true
        model.showSampleAnswer()
        return true
    }

    func showAnswer(_ answer: Answer) {
        displayedAnswer = answer
        let content = CapAnswerDetail(model: model, answer: answer)
        if let detail {
            detail.contentViewController = NSHostingController(rootView: content)
        } else {
            detail = makeWindow("Answer", size: CGSize(width: 520, height: 340),
                                autosave: "CapAnswer", content: content)
            let toolbar = NSToolbar(identifier: Self.answerToolbar)
            toolbar.delegate = self
            toolbar.displayMode = .iconAndLabel
            detail?.toolbar = toolbar
            detail?.toolbarStyle = .unifiedCompact
        }
        detail?.toolbar?.validateVisibleItems()
        show(detail)
    }

    func showWorkspace() {
        if workspace == nil {
            workspace = makeWindow(
                "Cap", size: CGSize(width: 660, height: 560), autosave: "CapWorkspace",
                content: WorkspaceView(model: model, showModels: { [weak self] in self?.showSettings(at: .ai) },
                                       reselectCapture: { [weak self] in
                    self?.workspace?.orderOut(nil)
                    self?.model.reselectCapture()
                })
            )
            let toolbar = NSToolbar(identifier: "Cap.Workspace")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            workspace?.toolbar = toolbar
            workspace?.toolbarStyle = .unified
        }
        show(workspace)
    }

    private static let answerToolbar = NSToolbar.Identifier("Cap.Answer")
    private static let copyItem = NSToolbarItem.Identifier("Cap.CopyAnswer")
    private static let imageItem = NSToolbarItem.Identifier("Cap.OpenImage")
    private static let historyItem = NSToolbarItem.Identifier("Cap.History")
    private static let settingsItem = NSToolbarItem.Identifier("Cap.Settings")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbar.identifier == Self.answerToolbar
            ? [.flexibleSpace, Self.copyItem]
            : [Self.imageItem, .flexibleSpace, Self.historyItem, Self.settingsItem]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let label: String
        let symbol: String
        let action: Selector
        switch identifier {
        case Self.copyItem:
            (label, symbol, action) = ("Copy Answer", "document.on.document", #selector(copyDisplayedAnswer))
        case Self.imageItem:
            (label, symbol, action) = ("Open Image…", "photo", #selector(openImage))
        case Self.historyItem:
            (label, symbol, action) = ("History", "clock", #selector(openHistory))
        case Self.settingsItem:
            (label, symbol, action) = ("Settings", "gearshape", #selector(openSettings))
        default: return nil
        }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.toolTip = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.target = self
        item.action = action
        return item
    }

    @objc private func copyDisplayedAnswer() {
        guard let displayedAnswer, !displayedAnswer.clipboardText.isEmpty else { return }
        model.copy(displayedAnswer)
    }

    @objc private func openHistory() { showSettings(at: .history) }
    @objc private func openSettings() { showSettings() }

    @objc func openImage() {
        guard !model.phase.busy else { return }
        showWorkspace()
        guard let workspace, workspace.attachedSheet == nil else { return }
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.image]
        dialog.allowsMultipleSelection = false
        dialog.canChooseDirectories = false
        dialog.message = "Choose an image containing a question."
        dialog.beginSheetModal(for: workspace) { [weak self] response in
            guard response == .OK, let url = dialog.url else { return }
            self?.model.useImage(url)
        }
    }

    func showFloatingAnswer() {
        if floating == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 332, height: 140),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.contentViewController = NSHostingController(rootView: FloatingAnswerView(
                model: model, close: { [weak self] in self?.floating?.orderOut(nil) },
                details: { [weak self] in
                    guard let self, let answer = self.model.answer else { return }
                    self.floating?.orderOut(nil)
                    self.showAnswer(answer)
                }
            ))
            floating = panel
        }
        guard let floating else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            floating.setFrameTopLeftPoint(NSPoint(x: frame.maxX - floating.frame.width - 18, y: frame.maxY - 16))
        }
        floating.orderFrontRegardless()
    }

    private func makeWindow<Content: View>(
        _ title: String, size: CGSize, autosave: String? = nil,
        style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable],
        content: Content
    ) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = style
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        if style.contains(.resizable) { window.collectionBehavior.insert(.fullScreenPrimary) }
        window.setContentSize(size)
        window.contentMinSize = size
        window.center()
        if let autosave { window.setFrameAutosaveName(autosave) }
        return window
    }

    private func show(_ window: NSWindow?) {
        guard let window else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
