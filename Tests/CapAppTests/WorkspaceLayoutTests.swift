import CapCore
import SwiftUI
import XCTest
@testable import CapApp

final class WorkspaceLayoutTests: XCTestCase {
    @MainActor
    func testSettingsSearchAndDeepLinks() {
        let navigation = SettingsNavigation()
        navigation.search = "app details"
        XCTAssertEqual(SettingsPage.allCases.filter { $0.matches(navigation.search) }, [.capture])
        navigation.select(.guide)
        XCTAssertEqual(navigation.page, .guide)
        XCTAssertTrue(navigation.search.isEmpty)
        XCTAssertTrue(SettingsPage.guide.matches("calculator"))
    }

    @MainActor
    func testOptionalSetupReturnsToThePreviousScreen() {
        let navigation = SetupNavigation()
        navigation.start(at: .welcome)
        navigation.advance(to: .practice)
        navigation.back()
        XCTAssertEqual(navigation.step, .welcome)
        navigation.start(at: .permissions)
        XCTAssertFalse(navigation.canGoBack)
        navigation.advance(to: .practice)
        navigation.back()
        XCTAssertEqual(navigation.step, .permissions)
    }

    @MainActor
    func testOffscreenWindows() async throws {
        _ = NSApplication.shared
        let suite = "cap.layout.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.pulses = false
        preferences.autoCopy = false
        preferences.history = false
        preferences.ocr = true
        preferences.reviewCaptures = true
        let model = WorkspaceModel(preferences: preferences)
        let view = WorkspaceView(model: model, showModels: {}, reselectCapture: {})
        XCTAssertEqual(model.phase.windowTitle, "New Question")
        try render(view, "question", 680, 410)
        preferences.endpoints = [.openCodeGo]
        preferences.endpointID = preferences.endpoints[0].id.uuidString
        model.question = "Which is the largest ocean on Earth?"
        model.hint = "Explain your answer in one sentence."
        try render(view, "compact", 560, 345, dark: true)
        model.showSampleAnswer()
        XCTAssertEqual(model.phase.windowTitle, "Answer")
        try render(view, "answer", 560, 345)
        preferences.endpointID = ""
        let url = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input", withExtension: "png",
                                                   subdirectory: "Fixtures"))
        model.useImage(url)
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while model.phase.busy && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.phase.windowTitle, "Review Capture", model.error ?? "")
        let recognized = try XCTUnwrap(model.reviewedQuestion)
        let layout = try XCTUnwrap(recognized.layout)
        let image = try XCTUnwrap(model.currentImage)
        model.reviewLayout = layout.focusing(on: 2)
        let inspector = LayoutInspector(image: image, text: recognized.text, original: layout, selection: .constant(model.reviewLayout))
        try render(inspector, "reading-order", 780, 480)
        let gridImage = try DocumentReaderTests.makeGrid()
        let cells = try await ImageReader.recognizeLayout(gridImage)
        let table = ScreenEvidence(lines: cells.lines, tables: [], imageSize: CGSize(width: 1200, height: 900),
                                   items: [], bounds: .zero, pointer: nil)
        let tableLayout = try XCTUnwrap(table.layout)
        XCTAssertTrue(tableLayout.regions.contains(where: \.isTable), table.text)
        let grid = LayoutInspector(image: gridImage, text: table.text, original: tableLayout,
                                   selection: .constant(tableLayout.focusing(on: 3)))
        try render(grid, "table-layout", 640, 360, dark: true)
        try render(view, "review", 820, 500)
        try render(view, "review-compact", 560, 345, dark: true)
        let input = Question(text: model.reviewText, image: Data([1]), choices: ["One", "Two", "Three"],
                             screenContext: "[Text] Practice question")
        let draft = CaptureDraft(input: input, endpoint: .openCodeGo, deep: true, source: .screen, mayBeClipped: true)
        model.reviewHint = "Include a short explanation.\nUse one line per step.\nShow all work."
        try render(CaptureReviewView(model: model, draft: draft, reselectCapture: {}), "review-remote", 560, 345)
        model.cancel()

        let setup = SetupNavigation()
        let onboarding = OnboardingView(model: model, navigation: setup, onPractice: {}, readAnswer: {}, onFinish: { _ in })
        try render(onboarding, "welcome", 500, 414)
        let navigation = SettingsNavigation()
        let settings = CapSettings(model: model, navigation: navigation, showSetup: { _ in }, showAnswer: { _ in })
        for page in SettingsPage.allCases {
            navigation.select(page)
            try render(settings, page.sidebarTitle, 752, 430, dark: page == .capture)
        }
    }

    /// Host the real SwiftUI view without ordering the window on screen or using Screen Recording.
    @MainActor
    private func render<V: View>(_ view: V, _ name: String, _ width: CGFloat, _ height: CGFloat,
                                 dark: Bool = false) throws {
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        let size = NSSize(width: width, height: height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(host.bounds.size, size, name)
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertGreaterThanOrEqual(rep.pixelsWide, Int(width), name)
        XCTAssertGreaterThanOrEqual(rep.pixelsHigh, Int(height), name)
        if let path = ProcessInfo.processInfo.environment["CAP_UI_PREVIEWS"], !path.isEmpty {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent(name + ".png"))
        }
    }
}
