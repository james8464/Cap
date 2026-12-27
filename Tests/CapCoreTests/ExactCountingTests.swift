import XCTest
@testable import CapCore

final class ExactCountingTests: XCTestCase {
    func testLargeTightlySpacedSelection() throws {
        // Only 1, 6, ..., 496 fits. Its sum is 24,850.
        for residue in [0, 50] {
            let problem = CountProblem(upperBound: 496, count: 100, minimumGap: 5, modulus: 100, residue: residue)
            XCTAssertEqual(try problem.solve(), residue == 50 ? 1 : 0)
        }
        let impossible = CountProblem(upperBound: 495, count: 100, minimumGap: 5, modulus: 100, residue: 0)
        XCTAssertEqual(try impossible.solve(), 0)
    }

    func testBenchmarkCount() throws {
        let problem = CountProblem(upperBound: 36, count: 11, minimumGap: 2, modulus: 7, residue: 0)
        XCTAssertEqual(try problem.solve(), 1_103_735)
    }

    func testBenchmarkFromOCRText() throws {
        let question = Question(text: """
        Combinatorics question
        How many 11-element subsets of {1, 2, ..., 36} have no two consecutive
        integers and have an element sum divisible by 7?
        Give the exact integer and a recurrence that computes it.
        """)
        let answer = try XCTUnwrap(Answer.exactCount(for: question))
        XCTAssertEqual(answer.calculation?.result, 1_103_735)
        XCTAssertTrue(answer.explanation.contains("D(i"))
    }

    func testDoesNotSilentlyDropAdditionalConstraints() throws {
        let question = Question(text: "How many 3-element subsets of the integers 1 to 12 have no two consecutive integers and have a sum divisible by 4 and contain 5?")
        XCTAssertNil(try Answer.exactCount(for: question))
    }

    func testBenchmarkWithMixedEllipsisFromScreenOCR() throws {
        let question = Question(text: """
        Combinatorics question
        How many 11-element subsets of {1, 2, ….., 36} have no two consecutive integers and have an element sum divisible by 7?
        Give the exact integer and a recurrence that computes it.
        """)
        XCTAssertEqual(try Answer.exactCount(for: question)?.calculation?.result, 1_103_735)
    }

    func testAgainstSmallExhaustiveSearch() throws {
        for gap in 1...4 {
            for residue in 0..<5 {
                let problem = CountProblem(upperBound: 8, count: 3, minimumGap: gap, modulus: 5, residue: residue)
                let bruteForce = (0..<256).filter { mask in
                    let values = (1...8).filter { mask & (1 << ($0 - 1)) != 0 }
                    return values.count == 3 && values.reduce(0, +) % 5 == residue &&
                        zip(values, values.dropFirst()).allSatisfy { $1 - $0 >= gap }
                }.count
                XCTAssertEqual(try problem.solve(), UInt64(bruteForce))
            }
        }
    }

    func testValidationAndEmptySelection() throws {
        XCTAssertThrowsError(try CountProblem(upperBound: 8, count: 3, minimumGap: 0, modulus: 5, residue: 0).solve())
        XCTAssertEqual(try CountProblem(upperBound: 8, count: 0, minimumGap: 5, modulus: 5, residue: 0).solve(), 1)
    }

    func testOverflowOnlyMattersForRequestedCount() throws {
        let bounded = CountProblem(upperBound: 500, count: 100, minimumGap: 5, modulus: 1, residue: 0)
        XCTAssertEqual(try bounded.solve(), 4_598_126)
        let overflowing = CountProblem(upperBound: 100, count: 50, minimumGap: 1, modulus: 1, residue: 0)
        XCTAssertThrowsError(try overflowing.solve()) {
            guard case CountError.overflow = $0 else { return XCTFail("Expected an overflow, got \($0)") }
        }
    }

    func testExplicitGapAndNonzeroResidue() throws {
        let text = "How many 2-element subsets of the integers 1 to 7 have a minimum gap of 3 between selected numbers and have an element sum congruent to 1 modulo 3?"
        let problem = try XCTUnwrap(CountProblem.parse(text))
        XCTAssertEqual(problem, CountProblem(upperBound: 7, count: 2, minimumGap: 3, modulus: 3, residue: 1))
        XCTAssertEqual(try problem.solve(), 3)
        XCTAssertNil(CountProblem.parse(text.replacingOccurrences(of: "gap of 3", with: "gap of 99999999999999999999")))
        XCTAssertNil(CountProblem.parse(text.replacingOccurrences(of: "congruent to 1", with: "congruent to 99999999999999999999")))
    }

}
