import CapCore
import XCTest
@testable import CapApp

final class ReadingLayoutTests: XCTestCase {
    private let page = CGSize(width: 1000, height: 600)

    private func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 110, _ h: CGFloat = 18) -> ScreenLine {
        ScreenLine(text: text, frame: CGRect(x: x / page.width, y: y / page.height,
                                             width: w / page.width, height: h / page.height))
    }

    func testTwoIndependentQuestionsWithAlignedChoicesBelowSharedHeading() {
        let first = [line("Which ocean?", 40, 70, 230), line("A. Pacific", 52, 106), line("B. Atlantic", 52, 140)]
        let second = [line("Which tree?", 524, 69, 290), line("A. Oak", 540, 104), line("B. Fir", 541, 142)]
        let heading = line("Geography and nature", 40, 14, 800, 28)
        let layout = ReadingLayout.analyze((second + [heading] + first).reversed(), imageSize: page)
        XCTAssertEqual(layout.tableCount, 0)
        XCTAssertEqual(layout.blocks.map(\.text), [heading.text, "Which ocean?\nA. Pacific\nB. Atlantic",
                                                    "Which tree?\nA. Oak\nB. Fir"])
        XCTAssertEqual(layout.rows, [heading] + first + second)
        XCTAssertEqual(layout.blocks[1].frame, first.reduce(.null) { $0.union($1.frame) })
    }

    func testFragmentsStayWithChoiceAndNextQuestionStartsNewBlock() {
        let lines = [line("Which one?", 40, 20), line("○", 40, 52, 14), line("One", 68, 53),
                     line("○", 40, 84, 14), line("Two", 68, 85), line("Which next?", 40, 120),
                     line("○ Three", 40, 151), line("○ Four", 40, 183)]
        let layout = ReadingLayout.analyze(lines, imageSize: page)
        XCTAssertEqual(layout.blocks.map(\.text), ["Which one?\n○ One\n○ Two", "Which next?\n○ Three\n○ Four"])
        XCTAssertEqual(layout.rows[1].frame, lines[1].frame.union(lines[2].frame))
    }

    func testNeighboringNumericAnswersAreNotTreatedAsTableData() {
        let left = [line("6 × 5?", 20, 15), line("15", 20, 42), line("20", 20, 69), line("30", 20, 96)]
        let right = [line("6 × 6?", 550, 15), line("28", 550, 42), line("36", 550, 69), line("42", 550, 96)]
        let layout = ReadingLayout.analyze(right + left, imageSize: page)
        XCTAssertEqual(layout.tableCount, 0)
        XCTAssertEqual(layout.rows, left + right)
    }

    func testNumericGridIncludesSingleDigitsAndDecimals() {
        let cells = [line("x", 20, 10), line("y", 320, 10), line("z", 625, 10),
                     line("1", 20, 40), line("1.5", 320, 40),
                     line("2.0", 20, 71), line("5", 320, 71), line("9", 625, 71)]
        let layout = ReadingLayout.analyze(cells, imageSize: page)
        XCTAssertEqual(layout.text, "x\ty\tz\n1\t1.5\t\n2.0\t5\t9")
    }

    func testNativeCannotRepartitionRecognizedNumbers() {
        let cells = [line("First", 20, 10), line("Second", 320, 10), line("1", 20, 40), line("23", 320, 40)]
        let mismatch = ScreenTable(rows: [["First", "Second"], ["12", "3"]],
                                   frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        let layout = ReadingLayout.analyze(cells, tables: [mismatch], imageSize: page)
        XCTAssertEqual(layout.tableCount, 0)
        XCTAssertFalse(layout.text.contains("12"))
    }

    func testSparseTablePreservesInteriorBlanksAndRightAlignedValues() {
        let cells = [
            line("City", 80, 10), line("Low", 360, 10, 60), line("High", 620, 10, 60),
            line("Rome", 81, 39), line("18", 402, 40, 18), line("26", 662, 40, 18),
            line("Paris", 80, 71), line("23", 661, 71, 18),
            line("Oslo", 80, 100), line("9", 411, 100, 9), line("14", 660, 100, 20)
        ]
        let layout = ReadingLayout.analyze(cells.reversed(), imageSize: page)
        XCTAssertEqual(layout.tableCount, 1)
        XCTAssertEqual(layout.text, "City\tLow\tHigh\nRome\t18\t26\nParis\t\t23\nOslo\t9\t14")
        XCTAssertEqual(layout.rows.count, 4)
        XCTAssertEqual(layout.rows[2].frame, cells[6].frame.union(cells[7].frame))
    }

    func testNativeTableRequiresMatchingOCRInTheSameRegionAndOrder() {
        let cells = [line("Name", 10, 20), line("Color", 210, 20), line("Sky", 10, 51), line("Blue", 210, 51)]
        let note = line("Footnote", 10, 128)
        let rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.15)
        let valid = ScreenTable(rows: [["Name", "Color"], ["Sky", "Blue"]], frame: rect)
        let layout = ReadingLayout.analyze(cells + [note], tables: [valid, valid], imageSize: page)
        XCTAssertEqual(layout.tableCount, 1)
        XCTAssertEqual(layout.rows.map(\.text), ["Name\tColor", "Sky\tBlue", "Footnote"])
        XCTAssertTrue(layout.blocks.first?.isTable == true)
        for invalid in [ScreenTable(rows: [["Name", "Color"], ["Sky", "Green"]], frame: rect),
                        ScreenTable(rows: [["Name", "Color"], ["Blue", "Sky"]], frame: rect),
                        ScreenTable(rows: valid.rows, frame: rect.offsetBy(dx: 0, dy: 0.5))] {
            let rejected = ReadingLayout.analyze(cells, tables: [invalid], imageSize: page)
            XCTAssertEqual(rejected.tableCount, 0)
            XCTAssertFalse(rejected.text.contains("Green"))
        }
    }

    func testProseColumnsAreReadDownBeforeAcross() {
        let left = [line("First paragraph", 20, 20, 320), line("continues here.", 20, 47, 305),
                    line("Next paragraph", 20, 116, 320)]
        let right = [line("Other column", 460, 21, 400), line("text goes here", 460, 48, 375), line("and here.", 460, 73)]
        let layout = ReadingLayout.analyze(right + left, imageSize: page)
        XCTAssertEqual(layout.tableCount, 0)
        XCTAssertEqual(layout.rows, left + right)
        XCTAssertEqual(layout.blocks.map(\.text), ["First paragraph\ncontinues here.", "Next paragraph",
                                                    "Other column\ntext goes here\nand here."])
    }

    func testWrappedCalculationPreservesExactSolver() throws {
        let values = [line("Practice", 20, 10, 180, 27),
                      line("How many 11-element subsets of {1, 2, ..., 36} have no two consecutive", 20, 59, 790),
                      line("integers and have an element sum divisible by 7?", 20, 84, 564)]
        let layout = ReadingLayout.analyze(values.reversed(), imageSize: page)
        XCTAssertEqual(try Answer.exactCount(for: Question(text: layout.text))?.calculation?.result, 1_103_735)
    }

    func testDenseOrUnpositionedTextPreservesOriginalOrderWithoutInventingStructure() {
        let dense = (0..<4096).map { line(String($0), CGFloat($0 % 50), CGFloat($0 % 100)) }
        let broken = [line("Top", 20, 10), ScreenLine(text: "Bottom", frame: .null)]
        for lines in [dense, broken, []] {
            let layout = ReadingLayout.analyze(lines, imageSize: page)
            XCTAssertEqual(layout.text, lines.map(\.text).joined(separator: "\n"))
            XCTAssertEqual(layout.tableCount, 0)
        }
    }
}
