import AppKit
import CapCore
import Observation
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

    func showSettings(at page: SettingsPage? = nil) {
        if settings == nil {
            settings = makeWindow(
                "Settings", size: CGSize(width: 820, height: 562), autosave: "CapSettingsSidebar",
                minimum: CGSize(width: 752, height: 430),
                content: CapSettings(model: model, navigation: navigation, showSetup: { [weak self] step in
                    self?.showSetup(at: step)
                }, showAnswer: { [weak self] answer in self?.showAnswer(answer) })
            )
            settings?.toolbarStyle = .unified
        }
        if let page { navigation.select(page) }
        else if settings?.isVisible != true { navigation.search = "" }
        show(settings)
    }

    func showSetup(at step: SetupStep) {
        setup.start(at: step)
        if welcome == nil {
            let window = makeWindow(
                "Cap Setup", size: CGSize(width: 500, height: 414),
                style: [.titled, .closable, .resizable], minimum: CGSize(width: 460, height: 360),
                content: OnboardingView(model: model, navigation: setup, onPractice: { [weak self] in
                    _ = self?.runSetupPractice()
                }, readAnswer: { [weak self] in
                    guard let self, let answer = self.model.answer else { return }
                    self.showAnswer(answer)
                }, onFinish: { [weak self] openQuestion in
                    guard let self else { return }
                    self.model.preferences.completedSetup = true
                    self.welcome?.close()
                    if openQuestion { self.showQuestion() }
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
                "New Question", size: model.phase == .reviewing ? CGSize(width: 820, height: 500) : CGSize(width: 680, height: 410),
                autosave: "CapComposer",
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
            toolbar.allowsUserCustomization = true
            toolbar.autosavesConfiguration = true
            workspace?.toolbar = toolbar
            workspace?.toolbarStyle = .unifiedCompact
            updateWorkspaceChrome()
        }
        show(workspace)
    }

    private func updateWorkspaceChrome() {
        withObservationTracking {
            let phase = model.phase
            workspace?.title = phase.windowTitle
            workspace?.toolbar?.validateVisibleItems()
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateWorkspaceChrome() }
        }
    }

    func showQuestion() {
        model.returnToQuestion()
        showWorkspace()
    }

    private static let answerToolbar = NSToolbar.Identifier("Cap.Answer")
    private static let copyItem = NSToolbarItem.Identifier("Cap.CopyAnswer")
    private static let selectAreaItem = NSToolbarItem.Identifier("Cap.SelectArea")
    private static let imageItem = NSToolbarItem.Identifier("Cap.OpenImage")
    private static let historyItem = NSToolbarItem.Identifier("Cap.History")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        switch toolbar.identifier {
        case Self.answerToolbar: [.flexibleSpace, Self.copyItem]
        default: [.flexibleSpace, Self.selectAreaItem, Self.imageItem, Self.historyItem]
        }
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let label: String
        let symbol: String
        let action: Selector
        switch identifier {
        case Self.copyItem:
            (label, symbol, action) = ("Copy Answer", "doc.on.doc", #selector(copyDisplayedAnswer))
        case Self.selectAreaItem:
            (label, symbol, action) = ("Select an Area", "viewfinder", #selector(selectArea))
        case Self.imageItem:
            (label, symbol, action) = ("Open Image…", "photo", #selector(openImage))
        case Self.historyItem:
            (label, symbol, action) = ("Answer History", "clock", #selector(openHistory))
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

extension CapWindows: NSToolbarItemValidation {
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        switch item.itemIdentifier {
        case Self.selectAreaItem, Self.imageItem: !model.phase.busy && model.phase != .reviewing
        case Self.copyItem: displayedAnswer?.clipboardText.isEmpty == false
        default: true
        }
    }
}

extension WorkspaceModel.Phase {
    var windowTitle: String {
        switch self {
        case .idle: "New Question"
        case .reviewing: "Review Capture"
        case .done: "Answer"
        case .failed: "Question"
        case .selecting, .capturing, .reading, .analyzing: "Working"
        }
    }
}
