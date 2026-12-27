import CoreText
import XCTest
@testable import CapApp

final class DocumentReaderTests: XCTestCase {
    func testReadReturnsEmptyOnErrorAndTimeout() async throws {
        let failed = try await DocumentReader.boundedRead(timeout: .seconds(1)) {
            throw CocoaError(.fileReadCorruptFile)
        }
        XCTAssertTrue(failed.isEmpty)
        let fallback = try await DocumentReader.boundedRead(timeout: .milliseconds(20)) {
            try await Task.sleep(for: .seconds(10))
            return [ScreenTable(rows: [["late"]], frame: .zero)]
        }
        XCTAssertTrue(fallback.isEmpty)
    }

    func testCallerCancellationInterruptsWaiting() async {
        let (started, signal) = AsyncStream<Void>.makeStream()
        let task = Task {
            try await DocumentReader.boundedRead(timeout: .seconds(10)) {
                signal.yield()
                try await Task.sleep(for: .seconds(10))
                return []
            }
        }
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancellation must not be reported as an empty table")
        } catch is CancellationError {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    #if compiler(>=6.2)
    func testVisionGridUsesTopLeftCoordinatesAndKeepsEmptyCells() async throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("Requires Vision document recognition") }
        let image = try Self.makeGrid()
        let ocr = try await ImageReader.recognizeLayout(image)
        XCTAssertTrue(ScreenEvidence.suggestsTable(ocr.lines))
        // Test the native recognizer independently of the production latency budget.
        // The bounded fallback and cancellation paths have dedicated tests above.
        let tables = try await DocumentReader.tables(in: image, timeout: .seconds(45))
        let table = try XCTUnwrap(tables.first)
        XCTAssertEqual(table.rows.count, 5)
        XCTAssertEqual(table.rows.first, ["City", "North", "South", "Total"])
        XCTAssertEqual(table.rows.last, ["Boston", "24", "31", "55"])
        XCTAssertEqual(table.rows.dropFirst(2).first, ["Denver", "42", "", "42"])
        XCTAssertEqual(table.frame.minX, 0.10, accuracy: 0.05)
        XCTAssertEqual(table.frame.minY, 0.10, accuracy: 0.05)
        XCTAssertEqual(table.frame.maxY, 0.60, accuracy: 0.05)

        let evidence = ScreenEvidence(lines: ocr.lines, tables: tables,
                                      imageSize: CGSize(width: image.width, height: image.height),
                                      items: [], bounds: .zero, pointer: nil)
        XCTAssertTrue(evidence.layout?.regions.contains(where: \.isTable) == true)
        XCTAssertEqual(evidence.text, """
        City\tNorth\tSouth\tTotal
        Austin\t34\t26\t60
        Denver\t42\t\t42
        Seattle\t51\t32\t83
        Boston\t24\t31\t55
        """)
    }

    #endif

    // Synthetic fixture: five rows at y=90...540, well above the vertical center.
    static func makeGrid() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1200, height: 900, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
        context.setFillColor(gray: 0, alpha: 1)
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(2)
        let font = CTFontCreateWithName("Helvetica" as CFString, 36, nil)
        let rows = [
            ["City", "North", "South", "Total"],
            ["Austin", "34", "26", "60"],
            ["Denver", "42", "", "42"],
            ["Seattle", "51", "32", "83"],
            ["Boston", "24", "31", "55"]
        ]
        for (row, cells) in rows.enumerated() {
            for (col, text) in cells.enumerated() {
                let rect = CGRect(x: 120 + col * 240, y: 720 - row * 90, width: 240, height: 90)
                context.stroke(rect)
                context.textPosition = CGPoint(x: rect.minX + 22, y: rect.minY + 32)
                let string = NSAttributedString(string: text, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font
                ])
                CTLineDraw(CTLineCreateWithAttributedString(string), context)
            }
        }
        return try XCTUnwrap(context.makeImage())
    }
}
