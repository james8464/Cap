import XCTest
@testable import CapCore

final class CountingPracticeTests: XCTestCase {
    func testGuideUsesTheRealCalculator() async throws {
        for (example, expected) in [(CountingExample.screenshot, 1_103_735), (.small, 3)] {
            guard case let .solved(answer) = try await CountingPractice.evaluate(example.question) else {
                return XCTFail("Expected the guide example to work")
            }
            XCTAssertEqual(answer.calculation?.result, UInt64(expected))
            XCTAssertTrue(answer.isCalculated)
            XCTAssertEqual(answer, try Answer.exactCount(for: Question(text: example.question)))
        }
    }

    func testUnrecognisedConstraintsDoNotProduceATotal() async throws {
        let extra = try await CountingPractice.evaluate(CountingExample.extra.question)
        let blank = try await CountingPractice.evaluate("   \n")
        XCTAssertEqual(extra, .unsupported)
        XCTAssertEqual(blank, .empty)
        let simplified = CountingExample.extra.question.replacingOccurrences(of: " and contain 5", with: "")
        guard case .solved = try await CountingPractice.evaluate(simplified) else {
            return XCTFail("Removing the extra constraint should allow the calculation")
        }
    }

    func testBoundsAreExplained() async throws {
        let tooLarge = CountingExample.screenshot.question.replacingOccurrences(of: "36", with: "501")
        for question in [tooLarge, String(repeating: "a", count: 2_049)] {
            guard case let .invalid(reason) = try await CountingPractice.evaluate(question) else {
                return XCTFail("Expected a reason")
            }
            XCTAssertFalse(reason.isEmpty)
        }
    }

    func testCompareOnlyExplicitWholeNumbers() {
        let compare = CountingPractice.comparison
        XCTAssertNil(compare("   ", 0))
        XCTAssertTrue(compare(" 1,103,735 ", 1_103_735)?.contains("agree") == true)
        XCTAssertTrue(compare("1103735", 1_103_735)?.contains("agree") == true)
        XCTAssertTrue(compare("0", .max)?.contains("below") == true)
        XCTAssertTrue(compare(String(UInt64.max), 0)?.contains("above") == true)
        for invalid in ["12,34", "3.5", "-3", "The total is 3", "2, 3", "18446744073709551616"] {
            XCTAssertTrue(compare(invalid, 3)?.contains("whole number") == true)
        }
    }
}
