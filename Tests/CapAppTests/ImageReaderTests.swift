import AppKit
import CapCore
import XCTest
@testable import CapApp

final class ImageReaderTests: XCTestCase {
    private func benchmark() throws -> CGImage {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input",
                                                  withExtension: "png", subdirectory: "Fixtures"))
        return try ImageReader.load(file)
    }

    func testBenchmarkThroughVisionAndCalculator() async throws {
        let result = try await ImageReader.recognizeLayout(benchmark())
        let answer = try Answer.exactCount(for: Question(text: result.text))
        XCTAssertEqual(answer?.calculation?.result, 1_103_735, result.text)
        XCTAssertFalse(result.nearEdge)
        XCTAssertFalse(result.uncertainRows)
    }

    func testTimedOutAccurateReaderFallsBackToQuickRecognition() async throws {
        let result = try await ImageReader.recognizeLayout(benchmark(), accurateTimeout: 0)
        XCTAssertTrue(result.usedFastRecognition)
        XCTAssertTrue(result.text.contains("divisible by 7"), result.text)
    }

    func testDelayedAccurateResultWinsEvenWhenQuickPassFinishesFirst() async throws {
        let item = ScreenLine(text: "Grid", frame: CGRect(x: 0, y: 0, width: 0.4, height: 0.2))
        let expected = ImageReader.Recognition(lines: [item], nearEdge: false, uncertainRows: false, usedFastRecognition: false)
        for fallback in [nil, [], [item]] as [[ScreenLine]?] {
            let reading = try await ImageReader.firstReading(delay: .zero) {
                try await Task.sleep(for: .milliseconds(20))
                return expected
            } quick: {
                guard let fallback else { throw CaptureError.invalidImage }
                return ImageReader.Recognition(lines: fallback, nearEdge: false, uncertainRows: false, usedFastRecognition: true)
            }
            XCTAssertEqual(reading.lines, [item])
            XCTAssertFalse(reading.usedFastRecognition)
        }
    }

    func testWarmReadingNeverStartsFallback() async throws {
        let reading = try await ImageReader.firstReading(delay: .seconds(30)) {
            ImageReader.Recognition(lines: [], nearEdge: false, uncertainRows: false, usedFastRecognition: false)
        } quick: {
            XCTFail("A quick pass should not run once accurate OCR finishes")
            throw CaptureError.invalidImage
        }
        XCTAssertFalse(reading.usedFastRecognition)
    }

    func testSmallTextOnLargeDisplay() async throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 3200, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 3200, height: 2000))
        context.interpolationQuality = .high
        context.draw(try benchmark(), in: CGRect(x: 0, y: 1000, width: 852, height: 252))
        let image = try XCTUnwrap(context.makeImage())
        let result = try await ImageReader.recognizeLayout(image)
        XCTAssertTrue(result.text.localizedCaseInsensitiveContains("Combinatorics"), result.text)
        XCTAssertTrue(result.text.contains("divisible by 7"), result.text)
        XCTAssertTrue(result.nearEdge)
    }

    func testDiagramDetectionIncludesWholeWordsOnly() {
        let make: (String) -> ScreenLine = { ScreenLine(text: $0, frame: .zero) }
        XCTAssertFalse(ImageReader.hasDiagramTerms(["photograph", "suitable", "figurative"].map(make)))
        XCTAssertTrue(ImageReader.hasDiagramTerms(["Read", "📊 CHART!"].map(make)))
    }

    @MainActor
    func testMaximumAndAdaptiveEncodingPreserveSourcePixels() async throws {
        let suite = "cap.encoding.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = Preferences(defaults: defaults)
        preferences.ocr = false
        preferences.reviewCaptures = true
        let model = WorkspaceModel(preferences: preferences)
        let file = try XCTUnwrap(Bundle.module.url(forResource: "cap-benchmark-input", withExtension: "png",
                                                  subdirectory: "Fixtures"))
        for (expectedWidth, quality) in [(1420, 0.85), (1200, 0.55)] {
            model.useImage(file)
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            while model.phase.busy && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(model.phase, .reviewing)
            let original = try XCTUnwrap(model.currentImage)
            XCTAssertEqual(original.width, 1420)
            let jpeg = try XCTUnwrap(model.reviewedQuestion?.image)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
            XCTAssertEqual(CGImageSourceCreateImageAtIndex(source, 0, nil)?.width, expectedWidth)
            XCTAssertEqual(jpeg, try ImageReader.encode(original, longestEdge: expectedWidth, quality: quality))
            model.cancel()
            XCTAssertNil(model.currentImage)
            preferences.imageSize = 1200
            preferences.imageQuality = .smaller
        }
    }

    func testRejectsInvalidJPEGParameters() throws {
        let image = try benchmark()
        XCTAssertThrowsError(try ImageReader.encode(image, longestEdge: 0, quality: 0.8))
        XCTAssertThrowsError(try ImageReader.encode(image, longestEdge: 800, quality: .nan))
    }

    func testCancelledWorkReturnsCancellation() async throws {
        let image = try benchmark()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ImageReader.recognizeLayout(image)
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }

    func testGapUsesTypicalSpacingDespiteOneCompressedRow() throws {
        let lines: [ImageReader.Line] = [
            ("Which value? ", 0.91), ("10", 0.81), ("12", 0.74),
            ("13", 0.64), ("16", 0.44), ("21", 0.34)
        ].map { value, y in
            (value, CGRect(x: 0.015, y: y, width: 0.04, height: 0.025))
        }
        let gap = try XCTUnwrap(ImageReader.missingRow(in: lines))
        XCTAssertEqual(gap.index, 4)
        XCTAssertTrue(gap.region.contains(CGPoint(x: 0.035, y: 0.5525)))
        XCTAssertEqual(gap.region.minX, 0, accuracy: 0.001)
    }

    func testCompressedRowDoesNotImplyMissingRows() {
        let lines: [ImageReader.Line] = [
            ("Which value?", 0.9), ("10", 0.8), ("12", 0.745), ("13", 0.645), ("16", 0.545)
        ].map { value, y in
            (value, CGRect(x: 0.2, y: y, width: 0.04, height: 0.025))
        }
        XCTAssertNil(ImageReader.missingRow(in: lines))
    }
}
