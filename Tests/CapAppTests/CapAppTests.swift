import AppKit
import CapCore
import ImageIO
import XCTest
@testable import CapApp

final class CapAppTests: XCTestCase {
    @MainActor
    func testClipboardRestoresOriginalItemsAfterMultipleAnswers() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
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
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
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
        XCTAssertFalse(preferences.dropdowns)
        XCTAssertFalse(preferences.reviewCaptures)

        preferences.completedSetup = true
        preferences.deep = false
        preferences.ocr = false
        preferences.imageContext = false
        preferences.dropdowns = true
        preferences.reviewCaptures = true
        preferences.imageSize = 2400
        preferences.imageQuality = .high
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
        XCTAssertTrue(restored.dropdowns)
        XCTAssertTrue(restored.reviewCaptures)
        XCTAssertEqual(restored.imageSize, 2400)
        XCTAssertEqual(restored.imageQuality, .high)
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
        XCTAssertEqual(clamped.imageSize, 1600)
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

    func testDropdownWithoutQuestionWaitsForReview() {
        let choices = ["NEON", "GOLD", "IRON"]
        let dropdown = Question(text: "", choices: choices, pointerContext: true)
        let draft = CaptureDraft(input: dropdown, endpoint: nil, deep: false, source: .screen, mayBeClipped: false)
        XCTAssertTrue(draft.requiresReview)
        XCTAssertFalse(draft.hasQuestion(dropdown))
        XCTAssertTrue(draft.hasQuestion(Question(text: "Which label is second?", choices: choices, pointerContext: true)))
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
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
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
