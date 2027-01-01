import AppKit
import CapCore
import ImageIO
import XCTest
@testable import CapApp

@MainActor
private final class MemoryBoard: ClipboardBoard {
    var changeCount = 0
    var pasteboardItems: [NSPasteboardItem]? = []
    var rejectText = false
    @discardableResult func clearContents() -> Int {
        pasteboardItems = []
        changeCount += 1
        return changeCount
    }
    @discardableResult func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        guard !rejectText else { return false }
        let item = NSPasteboardItem()
        return item.setString(string, forType: type) && writeObjects([item])
    }
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        pasteboardItems = objects.compactMap { $0 as? NSPasteboardItem }
        changeCount += 1
        return true
    }
    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        pasteboardItems?.first?.string(forType: type)
    }
    func data(forType type: NSPasteboard.PasteboardType) -> Data? {
        pasteboardItems?.first?.data(forType: type)
    }
}

final class CapAppTests: XCTestCase {
    @MainActor
    func testFreshSetupKeepsModelChoiceAndPrivacyDefaults() throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        XCTAssertFalse(preferences.completedSetup)
        XCTAssertFalse(preferences.history)
        XCTAssertTrue(preferences.dropdowns)
        XCTAssertTrue(preferences.screenContext)
        XCTAssertTrue(preferences.ocr)
        XCTAssertTrue(preferences.deep)
        XCTAssertTrue(preferences.imageContext)
        XCTAssertEqual(preferences.imageSize, 2400)
        XCTAssertEqual(preferences.imageQuality, .high)
        XCTAssertTrue(preferences.endpoints.isEmpty)
        let model = WorkspaceModel(preferences: preferences)
        let data = Data(#"[{"name":"heavy","size":8000000000,"capabilities":["vision"]},{"name":"light","size":2000000000,"capabilities":["vision"]}]"#.utf8)
        model.models = try JSONDecoder().decode([LocalModel].self, from: data)
        preferences.deep = false
        XCTAssertEqual(model.selectedModel?.name, "light")
        preferences.model = "heavy"
        XCTAssertEqual(model.selectedModel?.name, "heavy")
        model.models.removeFirst()
        XCTAssertNil(model.selectedModel)
        XCTAssertEqual(Preferences(defaults: defaults).model, "heavy")
        preferences.model = ""
        XCTAssertEqual(model.selectedModel?.name, "light")
    }

    func testMissingNumericRowGeometry() throws {
        func line(_ value: String, _ y: CGFloat) -> ImageReader.Line {
            (value, CGRect(x: 0.25, y: y, width: 0.05, height: 0.025))
        }
        let rows = [line("Question?", 0.8), line("6", 0.7), line("9", 0.6),
                    line("• 12", 0.5), line("• 15", 0.4), line("Check answer", 0.3)]
        XCTAssertNil(ImageReader.missingRow(in: rows))
        for index in [1, 2, 3] {
            var broken = rows
            let omitted = broken.remove(at: index)
            let gap = try XCTUnwrap(ImageReader.missingRow(in: broken))
            XCTAssertEqual(gap.index, index)
            XCTAssertTrue(gap.region.contains(omitted.1))
        }
        XCTAssertNil(ImageReader.missingRow(in: [line("Question?", 0.8), line("6", 0.6), line("9", 0.5)]))
        XCTAssertNil(ImageReader.numericOption("○ O"))
    }

    @MainActor
    func testNativePasteboardRoundTrip() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try XCTSkipUnless(board.setString("Before", forType: .string), "macOS pasteboard service unavailable")
        let clipboard = ClipboardHistory(board: board)
        board.clearContents()
        let initial = NSPasteboardItem()
        initial.setString("Before", forType: .string)
        initial.setData(Data([42, 0, 7]), forType: .rtf)
        XCTAssertTrue(board.writeObjects([initial]))
        XCTAssertTrue(clipboard.copy("First answer"))
        XCTAssertTrue(clipboard.copy("Second answer"))
        XCTAssertEqual(board.string(forType: .string), "Second answer")
        clipboard.restoreClipboard()
        XCTAssertEqual(board.string(forType: .string), "Before")
        XCTAssertEqual(board.data(forType: .rtf), Data([42, 0, 7]))
        XCTAssertTrue(clipboard.copy("Third answer"))
        board.clearContents()
        XCTAssertTrue(board.setString("New user content", forType: .string))
        XCTAssertFalse(clipboard.canRestoreClipboard)
        clipboard.restoreClipboard()
        XCTAssertEqual(board.string(forType: .string), "New user content")
    }

    @MainActor
    func testFailedWritePreservesClipboard() async {
        let board = MemoryBoard()
        board.setString("Before", forType: .string)
        board.rejectText = true
        let clipboard = ClipboardHistory(board: board)
        XCTAssertFalse(clipboard.copy("Answer"))
        XCTAssertFalse(clipboard.canRestoreClipboard)
        XCTAssertEqual(board.string(forType: .string), "Before")
    }

    @MainActor
    func testWindowPinnedToFrontmostEligibleWindowOfRequestedProcess() async {
        func window(_ id: Int, _ pid: Int, layer: Int = 0, width: Int = 800, height: Int = 600) -> [String: Any] {
            [kCGWindowNumber as String: NSNumber(value: id), kCGWindowOwnerPID as String: NSNumber(value: pid),
             kCGWindowLayer as String: layer,
             kCGWindowBounds as String: CGRect(x: 0, y: 0, width: width, height: height).dictionaryRepresentation]
        }
        let windows = [window(1, 50), window(2, 60, layer: 1), window(3, 60, width: 10),
                       window(4, 60), window(5, 60)]
        XCTAssertEqual(CaptureService.firstWindow(in: windows, processID: 60), 4)
        XCTAssertNil(CaptureService.firstWindow(in: windows, processID: 70))

        let named = windows.map { $0.merging([kCGWindowOwnerName as String: "Safari",
                                                kCGWindowName as String: "Quiz"]) { _, new in new } }
        let choices = CaptureService.choices(in: named + [window(9, 60)], excluding: 50)
        XCTAssertEqual(choices.map { $0.target.windowID }, [4, 5])
        XCTAssertEqual(choices.map { $0.target.processID }, [60, 60])
        XCTAssertEqual(choices.map(\.title), ["Safari — Quiz", "Safari — Quiz (2)"])

        let strip = window(6, 60, width: 1440, height: 90)
        let page = window(7, 60, width: 1440, height: 900)
        XCTAssertEqual(CaptureService.firstWindow(in: [strip, page], processID: 60), 7)
        XCTAssertEqual(CaptureService.firstWindow(in: [strip], processID: 60), 6)
        XCTAssertEqual(CaptureService.firstWindow(in: [strip, window(8, 60)], processID: 60), 6)
    }

    @MainActor
    func testPulseReadbackHandlesLagAndTimeout() async throws {
        var samples: [Bool?] = [nil, false, true]
        let success = try await AnswerFeedback.waitForState(true) { samples.removeFirst() }
        XCTAssertTrue(success)
        XCTAssertTrue(samples.isEmpty)
        let failure = try await AnswerFeedback.waitForState(false, timeout: .zero) { true }
        XCTAssertFalse(failure)
    }

    @MainActor
    func testCancelledPulseDoesNotReadNextConnection() async {
        let task = Task { @MainActor in
            try await AnswerFeedback.waitForState(true) { XCTFail("Read after cancellation"); return true }
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    @MainActor
    func testClipboardRestoresOriginalItemsAfterMultipleAnswers() async throws {
        let board = MemoryBoard()
        let initial = NSPasteboardItem()
        initial.setString("Before Cap", forType: .string)
        initial.setData(Data([42, 0, 7]), forType: .rtf)
        XCTAssertTrue(board.writeObjects([initial]))
        let clipboard = ClipboardHistory(board: board)

        clipboard.copy("First answer")
        clipboard.copy("Second answer")
        XCTAssertEqual(board.string(forType: .string), "Second answer")
        XCTAssertTrue(clipboard.canRestoreClipboard)
        clipboard.restoreClipboard()

        XCTAssertEqual(board.string(forType: .string), "Before Cap")
        XCTAssertEqual(board.data(forType: .rtf), Data([42, 0, 7]))
        XCTAssertFalse(clipboard.canRestoreClipboard)
    }

    @MainActor
    func testClipboardPreservesNewContentCopiedByAnotherApp() async throws {
        let board = MemoryBoard()
        let clipboard = ClipboardHistory(board: board)
        clipboard.copy("Cap answer")

        board.clearContents()
        board.setString("New user content", forType: .string)
        XCTAssertFalse(clipboard.canRestoreClipboard)
        clipboard.restoreClipboard()
        XCTAssertEqual(board.string(forType: .string), "New user content")

        clipboard.copy("Another answer")
        clipboard.restoreClipboard()
        XCTAssertEqual(board.string(forType: .string), "New user content")
    }

    @MainActor
    func testPreferencesPersistCaptureAndFeedbackControls() async throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        XCTAssertTrue(preferences.autoCopy)
        XCTAssertTrue(preferences.pulses)
        XCTAssertTrue(preferences.menuBarAnswer)
        XCTAssertFalse(preferences.notifications)
        XCTAssertFalse(preferences.history)
        XCTAssertTrue(preferences.dropdowns)
        XCTAssertFalse(preferences.reviewCaptures)

        preferences.completedSetup = true
        preferences.deep = false
        preferences.ocr = false
        preferences.imageContext = false
        preferences.dropdowns = false
        preferences.reviewCaptures = true
        preferences.imageSize = 1600
        preferences.imageQuality = .standard
        preferences.pulseOn = 450
        preferences.pulseOff = 600
        preferences.autoCopy = false
        preferences.pulses = false
        preferences.menuBarAnswer = false
        preferences.sound = true
        preferences.notifications = true
        preferences.resultWindow = true
        preferences.history = true
        preferences.model = "fixture"
        preferences.shortcuts[.pointer] = .standard(for: .display)
        var profile = EndpointProfile()
        profile.name = "Fixture"
        preferences.endpoints = [profile]
        preferences.endpointID = profile.id.uuidString

        let restored = Preferences(defaults: defaults)
        XCTAssertTrue(restored.completedSetup)
        XCTAssertFalse(restored.deep)
        XCTAssertFalse(restored.ocr)
        XCTAssertFalse(restored.imageContext)
        XCTAssertFalse(restored.dropdowns)
        XCTAssertTrue(restored.reviewCaptures)
        XCTAssertEqual(restored.imageSize, 1600)
        XCTAssertEqual(restored.imageQuality, .standard)
        XCTAssertEqual(restored.pulseOn, 450)
        XCTAssertEqual(restored.pulseOff, 600)
        XCTAssertFalse(restored.autoCopy)
        XCTAssertFalse(restored.pulses)
        XCTAssertFalse(restored.menuBarAnswer)
        XCTAssertTrue(restored.sound)
        XCTAssertTrue(restored.notifications)
        XCTAssertTrue(restored.resultWindow)
        XCTAssertTrue(restored.history)
        XCTAssertEqual(restored.model, "fixture")
        XCTAssertEqual(restored.shortcuts[.pointer], .standard(for: .display))
        XCTAssertEqual(restored.endpointID, profile.id.uuidString)
        XCTAssertEqual(restored.endpoints, [profile])

        defaults.set(0, forKey: "imageSize")
        defaults.set(0, forKey: "pulseOn")
        defaults.set(9999, forKey: "pulseOff")
        let clamped = Preferences(defaults: defaults)
        XCTAssertEqual(clamped.imageSize, 2400)
        XCTAssertEqual(clamped.pulseOn, 300)
        XCTAssertEqual(clamped.pulseOff, 350)
    }

    func testHistoryRoundTripAndClearInIsolatedStore() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HistoryStore(file: directory.appending(path: "history.json"))
        XCTAssertTrue(store.load().isEmpty)
        let answer = Answer(summary: "42", explanation: "Six times seven.", choices: [], model: "Fixture")
        let item = HistoryEntry(source: String(repeating: "q", count: 300), answer: answer)
        store.save([item])
        let persisted = try XCTUnwrap(store.load().first)
        XCTAssertEqual(persisted.id, item.id)
        XCTAssertEqual(persisted.answer, answer)
        XCTAssertEqual(persisted.source.count, 260)
        store.save([])
        XCTAssertTrue(store.load().isEmpty)
    }

    @MainActor
    func testImportedBenchmarkThroughReviewAndRecall() async throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.ocr = true
        preferences.imageContext = false
        preferences.reviewCaptures = true
        preferences.deep = true
        preferences.autoCopy = false
        preferences.history = false
        preferences.pulses = false
        preferences.notifications = false
        preferences.sound = false
        let workspace = WorkspaceModel(preferences: preferences)
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input",
                                                  withExtension: "png", subdirectory: "Fixtures"))
        workspace.useImage(file)
        try await waitForReview(workspace)
        // Exercise the editable review path even when Vision is unavailable.
        workspace.reviewText = "How many 11-element subsets of the integers 1 to 36 have no two consecutive integers and have a sum divisible by 7?"
        XCTAssertTrue(workspace.reviewHasQuestion)
        workspace.answerReviewedCapture()
        for _ in 0..<100 where workspace.phase.busy { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(workspace.phase, .done)
        XCTAssertEqual(workspace.answer?.calculation?.result, 1_103_735)
        var recalled: Answer?
        workspace.onShowAnswer = { recalled = $0 }
        workspace.showLastAnswer()
        XCTAssertEqual(recalled, workspace.answer)
        workspace.editCapture()
        XCTAssertEqual(workspace.phase, .reviewing)
        workspace.cancel()
        XCTAssertNil(workspace.currentImage)
        XCTAssertEqual(workspace.lastAnswer, recalled)
        let previous = recalled
        workspace.showSampleAnswer(reveal: true)
        XCTAssertEqual(recalled?.summary, "Pacific Ocean")
        XCTAssertEqual(workspace.lastAnswer, previous)
    }

    func testBenchmarkImageLoadingAndResizing() throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input",
                                                  withExtension: "png", subdirectory: "Fixtures"))
        let image = try ImageReader.load(file)
        XCTAssertEqual(image.width, 1420)
        XCTAssertEqual(image.height, 420)

        let jpeg = try ImageReader.encode(image, longestEdge: 1200, quality: ScreenshotQuality.high.jpeg)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let resized = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(resized.width, 1200)
        XCTAssertGreaterThan(resized.height, 0)
    }

    func testDefaultCaptureShortcutsAreDistinct() {
        let shortcuts = CaptureMode.allCases.map(CaptureShortcut.standard(for:))
        XCTAssertEqual(Set(shortcuts.map(\.description)), Set(["⌃⌥C", "⌃⌥S", "⌃⌥W", "⌃⌥A"]))
        XCTAssertTrue(shortcuts.allSatisfy { $0.menuModifiers == [.control, .option] })
        XCTAssertFalse(shortcuts.contains(.lastAnswer))
    }

    func testPointerCaptureIsClampedInDisplayCoordinates() {
        let display = CGRect(x: -1600, y: 80, width: 1600, height: 900)
        XCTAssertEqual(ScreenRegion.aroundPointer(CGPoint(x: -800, y: 530), on: display),
                       CGRect(x: 320, y: 130, width: 960, height: 640))
        XCTAssertEqual(ScreenRegion.aroundPointer(CGPoint(x: -1, y: 81), on: display),
                       CGRect(x: 640, y: 260, width: 960, height: 640))
        let small = CGRect(x: 1200, y: -340, width: 480, height: 320)
        XCTAssertEqual(ScreenRegion.aroundPointer(CGPoint(x: 1_201, y: -30), on: small),
                       CGRect(x: 0, y: 0, width: 480, height: 320))
    }

    func testDropdownSkipsDisabledPromptsAndUsesFirstReadableLabel() {
        let rows: [[String: Any]] = [
            [kAXRoleAttribute: kAXMenuItemRole, kAXEnabledAttribute: false, kAXTitleAttribute: "Choose an option"],
            [kAXRoleAttribute: kAXMenuItemRole, kAXTitleAttribute: " Paris "],
            [kAXRoleAttribute: kAXMenuItemRole, kAXTitleAttribute: " ", kAXDescriptionAttribute: "Tokyo"],
            [kAXRoleAttribute: kAXRowRole, kAXValueAttribute: "Cairo"]
        ]
        let actual = DropdownReader.labels(in: rows, allowRows: true, remaining: { true }) { $0 }
        XCTAssertEqual(actual, ["Paris", "Tokyo", "Cairo"])
    }

    func testDropdownNeverReturnsAPartialList() {
        let row: [String: Any] = [kAXRoleAttribute: kAXMenuItemRole, kAXTitleAttribute: "Option"]
        var timeLeft = true
        let interrupted = DropdownReader.labels(in: [row, row], allowRows: false, remaining: { timeLeft }) {
            timeLeft = false
            return $0
        }
        XCTAssertTrue(interrupted.isEmpty)
        let unreadable: [String: Any] = [kAXRoleAttribute: kAXMenuItemRole]
        XCTAssertTrue(DropdownReader.labels(in: [row, unreadable, row], allowRows: false, remaining: { true }) { $0 }.isEmpty)
        let full = Array(repeating: row, count: Question.maximumDropdownOptions)
        XCTAssertEqual(DropdownReader.labels(in: full, allowRows: false, remaining: { true }) { $0 }.count, full.count)
        XCTAssertTrue(DropdownReader.labels(in: full + [row], allowRows: false, remaining: { true }) { $0 }.isEmpty)
    }

    func testDropdownWithoutQuestionWaitsForReview() {
        let choices = ["NEON", "GOLD", "IRON"]
        let dropdown = Question(text: "", choices: choices, pointerContext: true)
        let draft = CaptureDraft(input: dropdown, endpoint: nil, deep: false, source: .screen, mayBeClipped: false)
        XCTAssertTrue(draft.requiresReview)
        XCTAssertFalse(draft.hasQuestion(dropdown))
        XCTAssertTrue(draft.hasQuestion(Question(text: "Which label is second?", choices: choices, pointerContext: true)))
    }

    @MainActor
    func testQuizPreviewHidesUnresolvedLabels() throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = WorkspaceModel(preferences: Preferences(defaults: defaults))
        for (labels, preview) in [(["B"], "B"), (["6", "9", "12", "15"], "9")] {
            let answer = Answer(summary: "9", explanation: "", choices: labels, model: "fixture",
                                confidence: 0.9, kind: .multipleChoice)
            XCTAssertEqual(workspace.answerPreview(limit: 48, for: answer), preview)
        }
    }

    @MainActor
    func testRemoteImageStaysInReviewAndCanBeCroppedOrDiscarded() async throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        var endpoint = EndpointProfile()
        endpoint.address = "https://cap-review.invalid/chat"
        endpoint.name = "Fixture"
        endpoint.model = "fixture"
        endpoint.acceptsImages = true
        preferences.deep = false
        preferences.ocr = false
        preferences.endpoints = [endpoint]
        preferences.endpointID = endpoint.id.uuidString
        let workspace = WorkspaceModel(preferences: preferences)
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input",
                                                  withExtension: "png", subdirectory: "Fixtures"))
        workspace.useImage(file)
        try await waitForReview(workspace)
        XCTAssertTrue(try XCTUnwrap(workspace.captureDraft).requiresRemoteApproval)
        XCTAssertNotNil(workspace.reviewedQuestion?.image)
        XCTAssertNil(workspace.answer)

        workspace.cropCapture(to: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        try await waitForReview(workspace)
        XCTAssertEqual(workspace.currentImage?.width, 710)
        workspace.reviewIncludesImage = false
        workspace.reviewText = "Corrected text"
        XCTAssertEqual(workspace.reviewedQuestion?.text, "Corrected text")
        XCTAssertNil(workspace.reviewedQuestion?.image)
        workspace.answerReviewedCapture()
        workspace.cancel()
        await Task.yield()
        XCTAssertEqual(workspace.phase, .reviewing)
        XCTAssertEqual(workspace.reviewText, "Corrected text")
        XCTAssertFalse(workspace.reviewIncludesImage)
        XCTAssertNil(workspace.answer)
        workspace.cancel()
        XCTAssertEqual(workspace.phase, .idle)
        XCTAssertNil(workspace.currentImage)
        XCTAssertNil(workspace.reviewedQuestion)
    }

    @MainActor
    func testTextOnlyEndpointKeepsCapturePreviewWithoutEncodingAnUpload() async throws {
        let suite = "app.localcap.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        var endpoint = EndpointProfile()
        endpoint.address = "https://cap-review.invalid/chat"
        endpoint.model = "fixture"
        endpoint.acceptsImages = false
        preferences.ocr = false
        preferences.imageContext = true
        preferences.endpoints = [endpoint]
        preferences.endpointID = endpoint.id.uuidString
        let workspace = WorkspaceModel(preferences: preferences)
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input",
                                                  withExtension: "png", subdirectory: "Fixtures"))

        workspace.useImage(file)
        try await waitForReview(workspace)
        XCTAssertEqual(workspace.currentImage?.width, 1420)
        XCTAssertNil(try XCTUnwrap(workspace.captureDraft).input.image)
        XCTAssertFalse(workspace.reviewHasQuestion)

        workspace.cropCapture(to: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        try await waitForReview(workspace)
        XCTAssertEqual(workspace.currentImage?.width, 710)
        XCTAssertNil(try XCTUnwrap(workspace.captureDraft).input.image)
        workspace.reviewText = "A typed question"
        XCTAssertTrue(workspace.reviewHasQuestion)
    }

    @MainActor
    private func waitForReview(_ workspace: WorkspaceModel) async throws {
        // Allow the 45-second cold Vision deadline and the 4-second table pass.
        let deadline = ContinuousClock.now.advanced(by: .seconds(55))
        while workspace.phase.busy && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(workspace.phase, .reviewing)
    }

    func testEndpointKeyScopeFollowsAddressAndAuthentication() {
        var original = EndpointProfile()
        original.address = "https://example.org/v1/chat/completions"
        original.auth = .bearer
        var edited = original
        edited.name = "Renamed"
        edited.model = "other-model"
        XCTAssertTrue(EndpointKeys.sameScope(original, edited))
        edited.auth = .anthropicKey
        XCTAssertFalse(EndpointKeys.sameScope(original, edited))
        edited = original
        edited.address = "https://other.example.org/v1/chat/completions"
        XCTAssertFalse(EndpointKeys.sameScope(original, edited))
        edited = EndpointProfile()
        edited.address = original.address
        edited.auth = original.auth
        XCTAssertFalse(EndpointKeys.sameScope(original, edited))
    }

}
