import AppKit
import CapCore
import XCTest
@testable import CapApp

final class ScreenContextTests: XCTestCase {
    private let frame = CGRect(x: -1000, y: 50, width: 600, height: 400)

    @MainActor
    func testAppDetailsOptOutPersistsIndependentlyOfDropdowns() throws {
        let suite = "cap.tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        XCTAssertTrue(preferences.screenContext)
        preferences.screenContext = false
        let restored = Preferences(defaults: defaults)
        XCTAssertFalse(restored.screenContext)
        XCTAssertTrue(restored.dropdowns)
        XCTAssertTrue(SettingsPage.capture.matches("app details"))
    }

    func testDoesNotRequestFieldValuesOrReadUnknownControls() {
        for role in [kAXTextFieldRole, kAXComboBoxRole, "AXTextArea", "AXCustom", kAXApplicationRole] {
            XCTAssertFalse(ScreenContextReader.isReadable(role, subrole: nil))
            XCTAssertTrue(ScreenContextReader.attributes(for: role).isEmpty)
            XCTAssertNil(ScreenContextReader.item(role: role, frame: frame, fields: [kAXTitleAttribute: "secret"]))
        }
        XCTAssertFalse(ScreenContextReader.isReadable(kAXStaticTextRole, subrole: kAXSecureTextFieldSubrole))
        XCTAssertFalse(ScreenContextReader.attributes(for: kAXPopUpButtonRole).contains(kAXValueAttribute))
    }

    func testReadingOrderRolesAndCaptureBounds() throws {
        let checkbox = try XCTUnwrap(ScreenContextReader.item(role: kAXCheckBoxRole,
            frame: CGRect(x: -970, y: 100, width: 60, height: 20),
            fields: [kAXTitleAttribute: " Three ", kAXValueAttribute: 1, kAXEnabledAttribute: false]))
        let text = try XCTUnwrap(ScreenContextReader.item(role: kAXStaticTextRole,
            frame: CGRect(x: -960, y: 70, width: 130, height: 20),
            fields: [kAXValueAttribute: " Which\n   one? "]))
        let clipped = try XCTUnwrap(ScreenContextReader.item(role: kAXButtonRole,
            frame: CGRect(x: -410, y: 200, width: 60, height: 20), fields: [kAXTitleAttribute: "Omit"]))
        XCTAssertEqual(ScreenContextReader.summary([checkbox, clipped, text], in: frame),
                       "[Text] Which one?\n[Checkbox, selected, disabled] Three")
        XCTAssertTrue(ScreenContextReader.matches(frame.offsetBy(dx: 1, dy: 0), frame))
        XCTAssertFalse(ScreenContextReader.matches(frame.offsetBy(dx: 5, dy: 0), frame))
        XCTAssertFalse(ScreenContextReader.matches(.null, frame))
    }

    func testContextIsBoundedAndNeverSplitsAnItem() throws {
        let label = String(repeating: "x", count: 1000)
        let item = try XCTUnwrap(ScreenContextReader.item(role: kAXStaticTextRole,
                                                         frame: frame, fields: [kAXValueAttribute: label]))
        let summary = ScreenContextReader.summary(Array(repeating: item, count: 80), in: frame)
        XCTAssertEqual(summary.split(separator: "\n").count, 4)
        XCTAssertLessThanOrEqual(summary.utf8.count, 4096)
        XCTAssertTrue(summary.hasSuffix(label))
        XCTAssertNil(ScreenContextReader.item(role: kAXStaticTextRole, frame: frame, fields: [kAXValueAttribute: label + label]))
    }

    func testReviewCanRemoveEachSourceBeforeSending() {
        let input = Question(text: "old", image: Data([1]), choices: ["A", "B"], hint: "old hint", screenContext: "[Text] App")
        let draft = CaptureDraft(input: input, endpoint: nil, deep: false, source: .screen, mayBeClipped: false)
        let textOnly = draft.reviewed(text: "corrected", hint: "edited", image: false, choices: false, context: false)
        XCTAssertEqual(textOnly.text, "corrected")
        XCTAssertEqual(textOnly.hint, "edited")
        XCTAssertNil(textOnly.image)
        XCTAssertTrue(textOnly.choices.isEmpty)
        XCTAssertTrue(textOnly.screenContext.isEmpty)
        let contextOnly = draft.reviewed(text: "", hint: "", image: false, choices: false, context: true)
        XCTAssertTrue(draft.hasQuestion(contextOnly))
        XCTAssertFalse(draft.hasQuestion(draft.reviewed(text: " ", hint: "hint", image: false, choices: true, context: false)))
    }

    @MainActor
    func testLiveWindowCaptureReadsOnlyVisibleStaticContent() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAP_LIVE_SCREEN_TEST"] == "1",
                          "Set CAP_LIVE_SCREEN_TEST=1 for the native window fixture.")
        // A command-line XCTest runner has no AppKit launch cycle to initialize WindowServer.
        _ = NSApplication.shared
        try XCTSkipUnless(CaptureService.authorized && AXIsProcessTrusted(), "Requires Screen Recording and Accessibility.")
        let script = try XCTUnwrap(Bundle.module.url(forResource: "ScreenFixture", withExtension: "swift", subdirectory: "Fixtures"))
        let marker = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let fixture = Process()
        fixture.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
        fixture.arguments = [script.path, marker.path]
        try fixture.run()
        defer {
            try? FileManager.default.removeItem(at: marker)
            if fixture.isRunning { fixture.terminate() }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(45))
        while !FileManager.default.fileExists(atPath: marker.path), fixture.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        let ids = try String(contentsOf: marker, encoding: .utf8).split(separator: " ")
        let pid = try XCTUnwrap(pid_t(try XCTUnwrap(ids.first)))
        let id = try XCTUnwrap(CGWindowID(try XCTUnwrap(ids.last)))
        try await Task.sleep(for: .milliseconds(400))
        let target = CaptureService.Target(processID: pid, windowID: id, pointer: .zero)
        let capture = try await CaptureService().capture(.window, target: target, includeContext: true)
        XCTAssertGreaterThanOrEqual(capture.image.width, 510)
        XCTAssertEqual(capture.processID, pid)
        let windowFrame = try XCTUnwrap(capture.windowFrame)
        let context = ScreenContextReader.read(processID: pid, windowFrame: windowFrame, bounds: capture.bounds, anchor: capture.anchor)
        // AppKit can expose the visible title as a separate static label once the window settles.
        // Require both content rows in order and reject every other item, including form values.
        func checkContent(_ details: String) {
            let rows = details.split(separator: "\n").filter { $0 != "[Text] Cap Screen Test" }
            XCTAssertEqual(rows, ["[Text] Which number is the square of three?", "[Checkbox, selected] Nine"])
        }
        checkContent(context)
        let bottom = CGRect(x: capture.bounds.minX, y: capture.anchor.y, width: capture.bounds.width, height: 120)
        XCTAssertTrue(ScreenContextReader.read(processID: pid, windowFrame: windowFrame, bounds: bottom, anchor: capture.anchor).isEmpty)

        // The app details should be usable alone, with no OCR or encoded screenshot.
        let suite = "cap.screen.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.screenContext = true
        preferences.ocr = false
        preferences.imageContext = false
        preferences.reviewCaptures = true
        let model = WorkspaceModel(preferences: preferences)
        model.capture(.window, window: .init(title: "Cap Screen Test", target: target))
        try await waitForReview(model)
        XCTAssertNil(model.reviewedQuestion?.image)
        checkContent(try XCTUnwrap(model.reviewedQuestion?.screenContext))
        XCTAssertTrue(model.reviewHasQuestion)
        model.reviewIncludesContext = false
        XCTAssertFalse(model.reviewHasQuestion)
        XCTAssertEqual(model.reviewedQuestion?.screenContext, "")
        model.reviewIncludesContext = true
        model.cropCapture(to: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        try await waitForReview(model)
        XCTAssertEqual(model.reviewedQuestion?.screenContext, "")
        XCTAssertFalse(model.reviewHasQuestion)
        model.cancel()
        XCTAssertNil(model.currentImage)

        // Same verified window, this time join Vision lines with the verified controls.
        preferences.ocr = true
        model.capture(.window, window: .init(title: "Cap Screen Test", target: target))
        try await waitForReview(model)
        let joined = try XCTUnwrap(model.reviewedQuestion)
        XCTAssertNotNil(joined.layout)
        XCTAssertTrue(joined.text.localizedCaseInsensitiveContains("square of three"), joined.text)
        XCTAssertTrue(joined.screenContext.contains("line "), joined.screenContext)
        XCTAssertFalse(joined.screenContext.contains("fixture"))
        model.reviewText = "Replace the whole question."
        XCTAssertNil(model.reviewedQuestion?.layout)
        checkContent(try XCTUnwrap(model.reviewedQuestion?.screenContext))
        model.reviewIncludesContext = false
        XCTAssertEqual(model.reviewedQuestion?.screenContext, "")
        model.cancel()
        XCTAssertNil(model.reviewLayout)
    }

    @MainActor
    private func waitForReview(_ model: WorkspaceModel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while model.phase.busy && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.phase, .reviewing, model.error ?? "")
    }
}
