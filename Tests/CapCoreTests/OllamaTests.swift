import XCTest
@testable import CapCore

final class OllamaTests: XCTestCase {
    func testReplyPreservesAnswerAndChoices() throws {
        let reply = """
        ```json
        {"answer":"B","explanation":"The second option matches.","choices":["B"]}
        ```
        """
        let answer = try Answer.parse(reply, model: "test", calculation: nil)
        XCTAssertEqual(answer.summary, "B")
        XCTAssertEqual(answer.choices, ["B"])
        XCTAssertEqual(answer.clipboardText, "B\n\nThe second option matches.")
    }

    func testPlainModelReplyIsRetained() throws {
        let answer = try Answer.parse("A useful text answer.", model: "test", calculation: nil)
        XCTAssertEqual(answer.clipboardText, "A useful text answer.")
        XCTAssertTrue(answer.choices.isEmpty)
    }

    func testRichAnswerMetadataAndLegacyHistory() throws {
        let reply = """
        {"answer":"12","explanation":"Read the graph.","choices":["C"],"menu_bar_text":"C",
         "figure_reading":"At x=4, y=12.","steps":["Read the axes."],"confidence":0.55}
        """
        let answer = try Answer.parse(reply, model: "fixture", calculation: nil)
        XCTAssertEqual(answer.menuBarText, "C")
        XCTAssertEqual(answer.figureReading, "At x=4, y=12.")
        XCTAssertEqual(answer.steps, ["Read the axes."])
        XCTAssertTrue(answer.lowConfidence)

        let legacy = #"{"summary":"9","explanation":"Add 4 and 5.","choices":[],"model":"fixture","incomplete":false}"#
        let decoded = try JSONDecoder().decode(Answer.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.summary, "9")
        XCTAssertFalse(decoded.lowConfidence)
        XCTAssertTrue(decoded.requiresReview)
        XCTAssertNil(decoded.menuBarText)
    }

    func testWrittenAnswerSignalsOnceAndCopiesOnlyTheAnswer() throws {
        let reply = #"{"question_type":"open_ended","answer":"1,103,735","explanation":"A recurrence checks this.","choices":[null],"confidence":0.9}"#
        let answer = try Answer.parse(reply, model: "fixture", calculation: nil)
        XCTAssertEqual(answer.capsLockPulses, [1])
        XCTAssertEqual(answer.automaticClipboardText, "1,103,735")
        XCTAssertTrue(answer.clipboardText.contains("A recurrence"))
    }

    func testChoiceAndDropdownFeedbackAndUncertainty() throws {
        let select = #"{"question_type":"multiple_select","answer":"Both","choices":["A",null,"C"],"confidence":0.9}"#
        let dropdown = #"{"question_type":"dropdown","answer":"Au","dropdown_option_index":2,"confidence":0.9}"#
        let falseAnswer = #"{"question_type":"true_false","answer":"False","confidence":0.9}"#
        let uncertain = #"{"question_type":"open_ended","answer":"Maybe","confidence":0.4}"#
        for (reply, counts) in [(select, [1, 3]), (dropdown, [2]), (falseAnswer, [2]), (uncertain, [])] {
            let answer = try Answer.parse(reply, model: "fixture", calculation: nil)
            XCTAssertEqual(answer.capsLockPulses, counts)
            XCTAssertNil(answer.automaticClipboardText)
        }
    }

    func testVisibleDropdownUsesMatchedLabelAndPositionForFeedback() throws {
        let response = try Answer.parse(
            #"{"question_type":"open_ended","answer":"gold-6d9a","dropdown_option_index":1,"confidence":0.9}"#,
            model: "fixture", calculation: nil)
        let answer = response.matchingDropdownOptions(["NEON-5F2A", "GOLD-6D9A", "IRON-8C4B"])
        XCTAssertEqual(answer.kind, .dropdown)
        XCTAssertEqual(answer.summary, "GOLD-6D9A")
        XCTAssertEqual(answer.choices, ["GOLD-6D9A"])
        XCTAssertEqual(answer.capsLockPulses, [2])
        XCTAssertNil(answer.automaticClipboardText)
        XCTAssertEqual(response.matchingDropdownOptions([]), response)
    }

    func testUnmatchedAndAmbiguousDropdownAnswersRequireReview() throws {
        let response = try Answer.parse(
            #"{"question_type":"dropdown","answer":"B","choices":["B"],"dropdown_option_index":2,"confidence":0.9}"#,
            model: "fixture", calculation: nil)
        for options in [["Copper", "Gold"], ["B", "B"]] {
            let answer = response.matchingDropdownOptions(options)
            XCTAssertTrue(answer.requiresReview)
            XCTAssertNil(answer.dropdownPosition)
            XCTAssertNil(answer.automaticClipboardText)
            XCTAssertTrue(answer.capsLockPulses.isEmpty)
        }
    }

    func testDropdownPulsesUseRowNumbersInsteadOfLetterLabels() {
        let response = Answer(summary: "A", explanation: "", choices: ["A"], model: "fixture",
                              confidence: 0.9, kind: .dropdown, dropdownPosition: 31)
        let visibleOptions = (1...29).map { "Option \($0)" } + ["A"]
        XCTAssertEqual(response.matchingDropdownOptions(visibleOptions).capsLockPulses, [30])
        XCTAssertTrue(response.capsLockPulses.isEmpty)
    }

    func testStructuredReplyAcceptsArrayAndDecimalAnswers() throws {
        let compound = try Answer.parse(
            #"{ "question_type": "ordering", "answer": ["C", "A", "B"], "choices": ["C", "A", "B"], "confidence": 0.9 }"#,
            model: "fixture", calculation: nil)
        XCTAssertEqual(compound.summary, "C, A, B")
        XCTAssertEqual(compound.capsLockPulses, [3, 1, 2])

        let decimal = try Answer.parse(
            #"{ "question_type": "open_ended", "answer": 2.5, "choices": [], "confidence": 0.9 }"#,
            model: "fixture", calculation: nil)
        XCTAssertEqual(decimal.automaticClipboardText, "2.5")
    }

    func testUngradedAnswersNeedReviewAndKeepEvidence() throws {
        let answer = try Answer.parse(
            #"{"answer":"42","evidence":["The chart shows 42 units."],"assumptions":["Units are in thousands."]}"#,
            model: "fixture", calculation: nil)
        XCTAssertTrue(answer.requiresReview)
        XCTAssertFalse(answer.isCalculated)
        XCTAssertNil(answer.automaticClipboardText)
        XCTAssertEqual(answer.capsLockPulses, [])
        XCTAssertEqual(answer.evidence, ["The chart shows 42 units."])
        XCTAssertEqual(answer.assumptions, ["Units are in thousands."])
        XCTAssertTrue(answer.clipboardText.contains("42"))
    }

    func testMalformedJSONCannotBecomeClipboardAnswer() throws {
        let invalid = """
        ```json
        {"choices":["B"]}
        ```
        """
        XCTAssertThrowsError(try Answer.parse(invalid, model: "fixture", calculation: nil)) { error in
            guard case InferenceError.invalidStructuredReply = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
        let partialChoices = try Answer.parse(
            #"{ "question_type": "multiple_select", "answer": "A, Pacific", "choices": ["A", "Pacific Ocean"] }"#,
            model: "fixture", calculation: nil)
        XCTAssertTrue(partialChoices.capsLockPulses.isEmpty)
        XCTAssertNil(partialChoices.automaticClipboardText)
    }

    func testLiveLocalModel() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAP_LIVE_TEST"] == "1",
                          "Set CAP_LIVE_TEST=1 to run against the installed local Ollama model.")
        let service = Ollama()
        let models = try await service.models()
        let model = try XCTUnwrap(models.min { $0.size < $1.size })
        let input = Question(text: "What is 4 plus 5? Give the answer as a single number.")
        let answer = try await service.answer(input, model: model, deep: false)
        XCTAssertTrue(answer.clipboardText.contains("9"), answer.clipboardText)
        XCTAssertFalse(answer.incomplete)
    }
}
