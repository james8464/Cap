import AppKit
import CapCore
import XCTest
@testable import CapApp

final class ReviewWorkflowTests: XCTestCase {
    @MainActor
    func testCropCancellationPreservesEditsAndDoesNotLetAnotherRequestReplaceReview() async throws {
        let suite = "cap.review.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.reviewCaptures = true
        preferences.ocr = false
        preferences.screenContext = true
        let model = WorkspaceModel(preferences: preferences)
        model.hint = "Original"
        let url = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input", withExtension: "png", subdirectory: "Fixtures"))
        model.useImage(url)
        try await waitForReview(model)
        XCTAssertEqual(model.reviewHint, "Original")
        XCTAssertTrue(try XCTUnwrap(model.reviewedQuestion).screenContext.isEmpty)
        model.reviewText = "My correction"
        model.reviewHint = "Updated"
        model.reviewIncludesImage = false
        let image = try XCTUnwrap(model.currentImage)

        model.useImage(url)
        XCTAssertEqual(model.phase, .reviewing)
        let bounds = CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        model.cropCapture(to: bounds)
        XCTAssertEqual(model.phase, .reading)
        model.cancel()
        await Task.yield()
        XCTAssertEqual(model.phase, .reviewing)
        XCTAssertTrue(model.currentImage === image)
        XCTAssertEqual(model.reviewText, "My correction")
        XCTAssertEqual(model.reviewedQuestion?.hint, "Updated")
        XCTAssertNil(model.reviewedQuestion?.image)

        model.cropCapture(to: bounds)
        try await waitForReview(model)
        XCTAssertEqual(model.currentImage?.width, image.width / 2)
        XCTAssertEqual(model.reviewedQuestion?.hint, "Updated")
        XCTAssertNil(model.reviewedQuestion?.image)
        XCTAssertTrue(model.reviewText.isEmpty)
        XCTAssertFalse(model.reviewHasQuestion)
        model.cancel()
        XCTAssertNil(model.currentImage)
        XCTAssertEqual(model.reviewHint, "")
        XCTAssertEqual(model.hint, "Original")
    }

    @MainActor
    func testHistorySearchAndIndividualDeletionUseIsolatedStore() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HistoryStore(file: directory.appending(path: "history.json"))
        let answer = Answer(summary: "Paris", explanation: "Capital of France", choices: [], model: "Fixture")
        let first = HistoryEntry(source: "City in Europe", answer: answer)
        let second = HistoryEntry(source: "Country quiz", answer: answer)
        XCTAssertTrue(first.matches(" EUROPE   paris Fixture "))
        XCTAssertTrue(first.matches("france"))
        XCTAssertFalse(first.matches("quiz"))
        XCTAssertTrue(second.matches(" "))
        store.save([first, second])
        let model = WorkspaceModel(historyStore: store)
        model.deleteHistoryEntry(first)
        XCTAssertEqual(model.history.map(\.id), [second.id])
        XCTAssertEqual(store.load().map(\.id), [second.id])
        model.clearHistory()
        XCTAssertTrue(store.load().isEmpty)
    }

    @MainActor
    private func waitForReview(_ model: WorkspaceModel) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while model.phase.busy && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.phase, .reviewing, model.error ?? "")
    }
}
