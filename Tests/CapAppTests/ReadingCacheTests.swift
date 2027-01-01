import AppKit
import CapCore
import XCTest
@testable import CapApp

final class ReadingCacheTests: XCTestCase {
    private func raster(_ width: Int, _ height: Int, mark: Int? = nil) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let mark {
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: width - 1, y: mark, width: 1, height: 1))
        }
        return try XCTUnwrap(context.makeImage())
    }

    func testEveryRowIncludingPartialStripInvalidatesCache() throws {
        let blank = try XCTUnwrap(ReadingCache.fingerprint(raster(55, 69)))
        for row in 0..<69 {
            XCTAssertNotEqual(try ReadingCache.fingerprint(raster(55, 69, mark: row)), blank)
        }
        XCTAssertEqual(try ReadingCache.fingerprint(raster(55, 69)), blank)
        XCTAssertNotEqual(try ReadingCache.fingerprint(raster(69, 55)), blank)
    }

    @MainActor func testCacheBoundsAndPressureEviction() async throws {
        let key = try XCTUnwrap(ReadingCache.fingerprint(raster(100, 70)))
        let cache = ReadingCache()
        var reading = ImageReader.Recognition(lines: [.init(text: "example", frame: .zero)], nearEdge: false,
                                              uncertainRows: false, usedFastRecognition: false)
        cache.save(reading, key: key)
        XCTAssertEqual(cache.lookup(key)?.text, "example")
        cache.clear()
        XCTAssertNil(cache.lookup(key))
        reading.weak = 1
        cache.save(reading, key: key)
        XCTAssertNil(cache.lookup(key))
    }

    @MainActor func testServicesCannotSubmitOrOverwriteDraft() async {
        let model = WorkspaceModel()
        XCTAssertFalse(model.openDraft(" "))
        XCTAssertFalse(model.openDraft(String(repeating: "a", count: 32001)))
        XCTAssertTrue(model.openDraft("First question"))
        XCTAssertFalse(model.openDraft("Replace"))
        XCTAssertEqual(model.question, "First question")
        XCTAssertEqual(model.phase, .idle)
    }

    @MainActor func testRepeatImportReusesIdenticalAccurateReading() async throws {
        let suite = "cap.repeat.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.reviewCaptures = true
        preferences.autoCopy = false
        preferences.notifications = false
        preferences.pulses = false
        preferences.sound = false
        let model = WorkspaceModel(preferences: preferences)
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input", withExtension: "png",
                                                  subdirectory: "Fixtures"))
        func waitForJob() async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(55))
            while model.phase.busy && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        model.useImage(file)
        try await waitForJob()
        let first = try XCTUnwrap(model.reviewedQuestion)
        XCTAssertEqual(model.readingStats?.cached, false)
        print("First import", try XCTUnwrap(model.readingStats).summary)
        model.reviewText = "How many 11-element subsets of the integers 1 to 36 have no two consecutive integers and have a sum divisible by 7?"
        model.answerReviewedCapture()
        try await waitForJob()
        XCTAssertEqual(model.phase, .done)
        model.useImage(file)
        try await waitForJob()
        XCTAssertEqual(model.readingStats?.cached, true)
        print("Repeat import", try XCTUnwrap(model.readingStats).summary)
        XCTAssertEqual(model.reviewedQuestion?.text, first.text)
        XCTAssertEqual(model.reviewedQuestion?.image, first.image)
        XCTAssertEqual(model.reviewedQuestion?.layout, first.layout)
        model.cancel()
    }

    func testDisplaySizesAndDenseReadingOrder() throws {
        for (width, height) in [(1280, 800), (1920, 1080), (2560, 1440), (3840, 2160)] {
            try autoreleasepool {
                let image = try raster(width, height, mark: height - 1)
                let start = ContinuousClock.now
                let key = try XCTUnwrap(ReadingCache.fingerprint(image))
                XCTAssertEqual(key, ReadingCache.fingerprint(image))
                print("Two fingerprints at \(width)×\(height) in \(start.duration(to: .now))")
                let rows = (0..<2000).map { ScreenLine(text: "Line \($0)", frame: .zero) }
                let result = ReadingLayout.analyze(rows, imageSize: CGSize(width: width, height: height))
                XCTAssertEqual(result.rows.map(\.text), rows.map(\.text))
            }
        }
    }
}
