import AppKit
import XCTest
@testable import CapApp

final class ScreenFusionTests: XCTestCase {
    private let bounds = CGRect(x: -800, y: -100, width: 500, height: 200)
    private let button = ScreenContextReader.Item(role: kAXButtonRole, frame: CGRect(x: -750, y: -50, width: 80, height: 20),
                                                  label: "Save", checked: nil, enabled: true)

    func testSpatialMatchPreservesOrderStateAndNonblankNumbers() {
        let checkbox = ScreenContextReader.Item(role: kAXCheckBoxRole,
            frame: CGRect(x: -500, y: -50, width: 80, height: 20), label: "Save", checked: true, enabled: false)
        let heading = ScreenContextReader.Item(role: kAXHeadingRole,
            frame: CGRect(x: -750, y: -80, width: 120, height: 20), label: "Test Form", checked: nil, enabled: true)
        let lines = [
            ScreenLine(text: "Test   Form", frame: CGRect(x: 0.10, y: 0.10, width: 0.20, height: 0.10)),
            ScreenLine(text: "  ", frame: .zero),
            ScreenLine(text: "Invisible", frame: .null),
            ScreenLine(text: "SAVE", frame: CGRect(x: 0.61, y: 0.26, width: 0.12, height: 0.08)),
            ScreenLine(text: "Save", frame: CGRect(x: 0.11, y: 0.26, width: 0.12, height: 0.08))
        ]
        let result = ScreenFusion.context(items: [checkbox, button, heading], bounds: bounds, lines: lines)
        XCTAssertEqual(result, """
            [Heading] Test Form (matches line 1)
            [Button] Save (matches line 4)
            [Checkbox, selected, disabled] Save (matches line 3)
            """)
    }

    func testNearbyCaptionNeverCopiesOCRIntoContextOrRewritesOriginalLabel() {
        let item = ScreenContextReader.Item(role: kAXRadioButtonRole, frame: button.frame,
            label: "Choice (near line 2)", checked: false, enabled: true)
        let caption = ScreenLine(text: "OCR only", frame: CGRect(x: 0.27, y: 0.25, width: 0.20, height: 0.1))
        let result = ScreenFusion.contexts(items: [item], bounds: bounds, lines: [caption])
        XCTAssertEqual(result.annotated, "[Radio button, unselected] Choice (near line 2) (near line 1)")
        XCTAssertEqual(result.plain, "[Radio button, unselected] Choice (near line 2)")
    }

    func testNoGuessForAmbiguityOtherColumnsOrInvalidBoxes() {
        let same = ScreenLine(text: "Save", frame: CGRect(x: 0.10, y: 0.25, width: 0.14, height: 0.10))
        let nearby = ScreenLine(text: "ABC", frame: same.frame)
        let otherColumn = ScreenLine(text: "Save", frame: CGRect(x: 0.60, y: 0.25, width: 0.14, height: 0.10))
        let otherRow = ScreenLine(text: "Save", frame: CGRect(x: 0.10, y: 0.40, width: 0.14, height: 0.10))
        let invalid = ScreenLine(text: "Save", frame: CGRect(x: -0.05, y: 0.25, width: 0.25, height: 0.10))
        for lines in [[], [same, same], [nearby, nearby], [otherColumn, otherRow, invalid], Array(repeating: same, count: 513)] {
            XCTAssertEqual(ScreenFusion.context(items: [button], bounds: bounds, lines: lines), button.description)
        }
    }

    func testByteBudgetNeverDisplacesVisibleControlsAndClippedItemsStayExcluded() {
        let visible = (0..<40).map { _ in ScreenContextReader.Item(role: kAXButtonRole,
            frame: button.frame, label: String(repeating: "é", count: 46), checked: nil, enabled: true) }
        let clipped = ScreenContextReader.Item(role: kAXButtonRole, frame: button.frame.offsetBy(dx: -60, dy: -30),
                                               label: "Hidden", checked: nil, enabled: true)
        let line = ScreenLine(text: "Caption", frame: CGRect(x: 0.27, y: 0.25, width: 0.20, height: 0.1))
        let output = ScreenFusion.contexts(items: visible + [clipped], bounds: bounds, lines: [line])
        XCTAssertLessThanOrEqual(output.annotated.utf8.count, 4096)
        XCTAssertEqual(output.plain, ScreenContextReader.summary(visible, in: bounds))
        XCTAssertEqual(output.annotated.split(separator: "\n").count, 40)
        XCTAssertFalse(output.annotated.contains("Hidden"))
    }
}
