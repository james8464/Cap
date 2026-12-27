import AppKit
import CapCore
import SwiftUI

@MainActor
final class CapWindows: NSObject, NSToolbarDelegate, NSSearchFieldDelegate {
    private let model: WorkspaceModel
    private let navigation = SettingsNavigation()
    private let setup = SetupNavigation()
    private var settings: NSWindow?
    private weak var settingsSearch: NSSearchToolbarItem?
    private var welcome: NSWindow?
    private var detail: NSWindow?
    private var displayedAnswer: Answer?
    private var workspace: NSWindow?
    private var floating: NSPanel?

    init(model: WorkspaceModel) {
        self.model = model
    }

    func showSettings(at page: SettingsPage? = nil) {
        if settings == nil {
            settings = makeWindow(
                navigation.page.rawValue, size: CGSize(width: 690, height: 540), autosave: "CapPreferences",
                style: [.titled, .closable, .resizable], minimum: CGSize(width: 620, height: 420),
                content: CapSettings(model: model, navigation: navigation, showSetup: { [weak self] step in
                    self?.showSetup(at: step)
                }, showAnswer: { [weak self] answer in self?.showAnswer(answer) }, showPage: { [weak self] page in
                    self?.selectSettingsPage(page)
                })
            )
            let toolbar = NSToolbar(identifier: Self.settingsToolbar)
            toolbar.delegate = self
            toolbar.displayMode = .iconAndLabel
            settings?.toolbarStyle = .preference
            settings?.toolbar = toolbar
            settings?.standardWindowButton(.zoomButton)?.isEnabled = false
            settings?.collectionBehavior.remove(.fullScreenPrimary)
            selectSettingsPage(navigation.page)
        }
        if let page { selectSettingsPage(page) }
        else if settings?.isVisible != true { selectSettingsPage(navigation.page) }
        show(settings)
    }

    private func selectSettingsPage(_ page: SettingsPage) {
        navigation.page = page
        navigation.search = ""
        settingsSearch?.searchField.stringValue = ""
        settingsSearch?.endSearchInteraction()
        settings?.title = page.rawValue
        settings?.toolbar?.selectedItemIdentifier = page.toolbarID
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        navigation.search = field.stringValue
    }

    @objc private func submitSettingsSearch(_ field: NSSearchField) {
        navigation.search = field.stringValue
        guard !navigation.search.isEmpty,
              let page = SettingsPage.allCases.first(where: { $0.matches(navigation.search) }) else { return }
        selectSettingsPage(page)
    }

    @objc private func switchSettingsPane(_ item: NSToolbarItem) {
        if let page = SettingsPage.allCases.first(where: { $0.toolbarID == item.itemIdentifier }) {
            selectSettingsPage(page)
        }
    }

    func showSetup(at step: SetupStep) {
        setup.step = step
        setup.hasPracticed = false
        if welcome == nil {
            let window = makeWindow(
                "Cap Setup", size: CGSize(width: 500, height: 414),
                style: [.titled, .closable, .resizable], minimum: CGSize(width: 460, height: 360),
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
        guard welcome?.isKeyWindow == true, setup.step == .practice, !model.phase.busy, model.phase != .reviewing else { return false }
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
                "Cap", size: CGSize(width: 740, height: 540), autosave: "CapQuestionWorkspace",
                minimum: CGSize(width: 560, height: 345),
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

    func showQuestion() {
        model.returnToQuestion()
        showWorkspace()
    }

    private static let settingsToolbar = NSToolbar.Identifier("Cap.Preferences")
    private static let searchItem = NSToolbarItem.Identifier("Cap.SearchSettings")
    private static let answerToolbar = NSToolbar.Identifier("Cap.Answer")
    private static let copyItem = NSToolbarItem.Identifier("Cap.CopyAnswer")
    private static let selectAreaItem = NSToolbarItem.Identifier("Cap.SelectArea")
    private static let imageItem = NSToolbarItem.Identifier("Cap.OpenImage")
    private static let historyItem = NSToolbarItem.Identifier("Cap.History")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        switch toolbar.identifier {
        case Self.settingsToolbar:
            [SettingsPage.general, .answers, .capture, .ai, .history, .guide, .about].map(\.toolbarID)
                + [.flexibleSpace, Self.searchItem]
        case Self.answerToolbar: [.flexibleSpace, Self.copyItem]
        default: [Self.selectAreaItem, Self.imageItem, .flexibleSpace, Self.historyItem]
        }
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbar.identifier == Self.settingsToolbar ? SettingsPage.allCases.map(\.toolbarID) : []
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if identifier == Self.searchItem {
            let item = NSSearchToolbarItem(itemIdentifier: identifier)
            item.label = "Search"
            item.preferredWidthForSearchField = 180
            item.searchField.placeholderString = "Search Settings"
            item.searchField.sendsWholeSearchString = true
            item.searchField.delegate = self
            item.searchField.target = self
            item.searchField.action = #selector(submitSettingsSearch(_:))
            settingsSearch = item
            return item
        }
        if let page = SettingsPage.allCases.first(where: { $0.toolbarID == identifier }) {
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = page.toolbarTitle
            item.toolTip = page.rawValue
            item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: page.rawValue)
            item.target = self
            item.action = #selector(switchSettingsPane(_:))
            return item
        }
        let label: String
        let symbol: String
        let action: Selector
        switch identifier {
        case Self.copyItem:
            (label, symbol, action) = ("Copy Answer", "document.on.document", #selector(copyDisplayedAnswer))
        case Self.selectAreaItem:
            (label, symbol, action) = ("Select an Area", "viewfinder", #selector(selectArea))
        case Self.imageItem:
            (label, symbol, action) = ("Open Image…", "photo", #selector(openImage))
        case Self.historyItem:
            (label, symbol, action) = ("History", "clock", #selector(openHistory))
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

    @objc private func selectArea() {
        guard !model.phase.busy, model.phase != .reviewing else { return }
        workspace?.orderOut(nil)
        let reopen: () -> Void = { [weak self] in self?.showWorkspace() }
        model.capture(.region, onCancellation: reopen, onCaptureFinished: reopen)
    }

    @objc func openImage() {
        guard !model.phase.busy else { return }
        showWorkspace()
        guard model.phase != .reviewing else { return }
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
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: FloatingAnswerView.size),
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
        minimum: CGSize? = nil,
        content: Content
    ) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = style
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        if style.contains(.resizable) { window.collectionBehavior.insert(.fullScreenPrimary) }
        window.setContentSize(size)
        window.contentMinSize = minimum ?? size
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
