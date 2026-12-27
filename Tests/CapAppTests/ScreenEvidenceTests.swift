import AppKit
import CapCore
import XCTest
@testable import CapApp

final class ScreenEvidenceTests: XCTestCase {
    private let bounds = CGRect(x: -800, y: 75, width: 800, height: 400)
    private let size = CGSize(width: 1600, height: 800)

    func testVisionOriginAndClampedPointerAcrossDisplays() throws {
        let row = ScreenLine(text: "South", visionBox: CGRect(x: 0.78, y: 0.02, width: 0.20, height: 0.06))
        XCTAssertEqual(row.frame.minY, 0.92, accuracy: 0.001)
        let rows = [ScreenLine(text: "North", frame: CGRect(x: 0.78, y: 0.02, width: 0.2, height: 0.06)), row]
        let focus = ScreenEvidence.nearestLine(to: CGPoint(x: -18, y: 455), bounds: bounds, rows: rows)
        XCTAssertEqual(focus, 2)
        XCTAssertNil(ScreenEvidence.nearestLine(to: CGPoint(x: -400, y: 240), bounds: bounds, rows: rows))
        XCTAssertNil(ScreenEvidence.nearestLine(to: CGPoint(x: 15, y: 455), bounds: bounds, rows: rows))
        XCTAssertNil(ScreenEvidence.nearestLine(to: CGPoint(x: -18, y: 455), bounds: bounds, rows: [row, row]))
    }

    func testColumnsAndControlReferencesUseFinalReadingOrder() throws {
        func line(_ text: String, _ x: Double, _ y: Double) -> ScreenLine {
            ScreenLine(text: text, frame: CGRect(x: x, y: y, width: 0.26, height: 0.048))
        }
        let rows = [line("Which city?", 0.63, 0.1), line("Which tree?", 0.12, 0.1), line("Oslo", 0.63, 0.18),
                    line("Oak", 0.12, 0.18), line("Elm", 0.12, 0.26), line("Rome", 0.63, 0.26)]
        let selected = ScreenContextReader.Item(role: kAXRadioButtonRole,
                                                frame: CGRect(x: -296, y: 147, width: 210, height: 20),
                                                label: "Oslo", checked: true, enabled: true)
        let evidence = ScreenEvidence(lines: rows, tables: [], imageSize: size, items: [selected], bounds: bounds,
                                      pointer: CGPoint(x: -275, y: 119))
        let layout = try XCTUnwrap(evidence.layout)
        XCTAssertEqual(layout.focusLine, 4)
        XCTAssertEqual(evidence.text, "Which tree?\nOak\nElm\n\nWhich city?\nOslo\nRome")
        XCTAssertTrue(evidence.appDetails.contains("selected] Oslo (matches line 5)"), evidence.appDetails)
        XCTAssertEqual(layout.frame(of: 4), rows[0].frame)
        XCTAssertEqual(layout.hitTest(CGPoint(x: 530, y: 47), in: bounds.size), 4)
        XCTAssertNil(layout.hitTest(CGPoint(x: 400, y: 47), in: bounds.size))

        let input = Question(text: evidence.text, screenContext: evidence.appDetails, layout: layout)
        let draft = CaptureDraft(input: input, endpoint: nil, deep: true, source: .screen,
                                 mayBeClipped: false, plainContext: evidence.plainAppDetails)
        let edited = draft.reviewed(text: evidence.text.replacingOccurrences(of: "Rome", with: "Paris"),
                                    hint: "", image: false, choices: false, context: true, layout: layout)
        XCTAssertNil(edited.layout)
        XCTAssertEqual(edited.screenContext, "[Radio button, selected] Oslo")
        XCTAssertFalse(edited.text.contains("Rome"))
        let noDetails = draft.reviewed(text: input.text, hint: "", image: false, choices: false,
                                       context: false, layout: layout.focusing(on: 1))
        XCTAssertEqual(noDetails.layout?.focusLine, 1)
        XCTAssertTrue(noDetails.screenContext.isEmpty)
        XCTAssertNil(layout.focusing(on: 70).focusLine)
    }

    func testSkipExpensiveDocumentPassForSimpleProse() {
        let lines = (0..<10).map { i in
            ScreenLine(text: "Chapter \\(i)", frame: CGRect(x: 0.1, y: Double(i) * 0.08, width: 0.60, height: 0.04))
        }
        XCTAssertFalse(ScreenEvidence.suggestsTable(lines))
        XCTAssertFalse(ScreenEvidence.suggestsTable([]))
        XCTAssertTrue(ScreenEvidence.suggestsTable(lines.map { ScreenLine(text: "17  25  81", frame: $0.frame) }))
    }
}
