import XCTest
@testable import CapCore

final class OllamaTests: XCTestCase {
    func testAutomaticModelBudgetAndSpeed() throws {
        let small = LocalModel(name: "small", size: 2_000_000_000, capabilities: ["vision"])
        let large = LocalModel(name: "large", size: 8_000_000_000, capabilities: ["vision"])
        let text = LocalModel(name: "text", size: 1_000_000_000, capabilities: nil)
        let models = [large, text, small]
        XCTAssertEqual(LocalModel.recommended(in: models, deep: true, memory: 16_000_000_000), small)
        XCTAssertEqual(LocalModel.recommended(in: models, deep: true, memory: 32_000_000_000), large)
        XCTAssertEqual(LocalModel.recommended(in: models, deep: false, memory: 32_000_000_000), small)
        XCTAssertEqual(LocalModel.recommended(in: [text], deep: false), text)
        XCTAssertNil(LocalModel.recommended(in: [], deep: true))
    }

    func testMissingAndContradictorySelectionsRequireReview() throws {
        for fields in [
            #""question_type":"true_false","answer":"Maybe","choices":["A"]"#,
            #""question_type":"dropdown","answer":"Blue","dropdown_option_index":0"#,
            #""question_type":"unknown","answer":"Maybe""#,
            #""question_type":"open_ended","answer":"Paris","choices":["B"]"#,
            #""question_type":"multiple_select","answer":"A, B","choices":["A",{"label":"B"}]"#
        ] {
            let answer = try Answer.parse(#"{\#(fields),"confidence":0.95}"#, model: "fixture", calculation: nil)
            XCTAssertTrue(answer.requiresReview, fields)
            XCTAssertTrue(answer.capsLockPulses.isEmpty, fields)
            XCTAssertNil(answer.automaticClipboardText, fields)
        }
    }

    func testNumericOptionTextIsNotAPosition() {
        let question = Question(text: "Which number is the square of 3?\r\n6\r\n9\r\n12\r\n15\r\nCheck answer")
        for labels in [[], ["9"], ["6", "9", "12", "15"], ["B"]] {
            let answer = Answer(summary: "9", explanation: "3 × 3", choices: labels, model: "fixture",
                                confidence: 0.9, kind: .multipleChoice).matchingOptions(in: question)
            XCTAssertEqual(answer.capsLockPulses, [2], "\(labels)")
            XCTAssertEqual(answer.choices, ["B"])
            XCTAssertEqual(answer.summary, "9")
            XCTAssertNil(answer.automaticClipboardText)
        }
    }

    func testAmbiguousQuizAnswersRequireReview() {
        for (summary, choices) in [("9", []), ("(9)", []), ("-2", []), ("B", ["C"]), ("Paris", ["A", "B"])] {
            let answer = Answer(summary: summary, explanation: "", choices: choices, model: "fixture",
                                confidence: 0.95, kind: .multipleChoice)
            XCTAssertTrue(answer.requiresReview)
            XCTAssertTrue(answer.capsLockPulses.isEmpty)
        }
    }

    func testRadioButtonsAndFooterDoNotCountAsRows() {
        let answer = Answer(summary: "Tokyo", explanation: "", choices: [], model: "fixture",
                            confidence: 0.9, kind: .multipleChoice)
        for text in ["Which city?\n• Paris\n• Tokyo\n• London\nSubmit", "Which city?\n○ Paris\n● Tokyo\n○ London\nNext",
                     "Which city?\nParis\nTokyo\nLondon\nSubmit"] {
            XCTAssertEqual(answer.matchingOptions(in: Question(text: text)).capsLockPulses, [2])
        }
        for text in ["Which city?\nTokyo\nNext", "Which city?\n○ Paris\nTokyo",
                     "Which city?\n○ Paris\n● Tokyo\n○ TOKYO"] {
            XCTAssertTrue(answer.matchingOptions(in: Question(text: text)).requiresReview)
        }
    }

    func testRecoverUnlabelledQuizRow() {
        let question = Question(text: "Which city?\nParis\nTokyo\nCairo\nLondon")
        for labels in [[], ["London"]] {
            let answer = Answer(summary: "London", explanation: "", choices: labels, model: "fixture",
                                confidence: 0.9, kind: .multipleChoice)
            let recovered = answer.matchingOptions(in: question)
            XCTAssertEqual(recovered.choices, ["D"])
            XCTAssertEqual(recovered.capsLockPulses, [4])
            for text in ["Which city?\nLondon\nLONDON", "Which city?\nA. Rome\nLondon",
                         "Navigation\nWhich city?\nRome\nLondon", "Which city?\nLondon"] {
                XCTAssertEqual(answer.matchingOptions(in: Question(text: text)), answer)
            }
        }
    }

    func testFullOptionListRequiresIndependentScreenOrder() {
        let options = ["Mozilla", "Microsoft", "Google", "The World Wide Web Consortium"]
        let answer = Answer(summary: options[3], explanation: "", choices: options, model: "fixture",
                            confidence: 0.95, kind: .multipleChoice)
        let text = "Quiz\nWho sets standards?\nMozilla\nMicrosoft\nGoogle\nThe World Wide Weh Concortim\nNext"
        let image = Data([1])
        let recovered = answer.matchingOptions(in: Question(text: text, image: image))
        XCTAssertEqual(recovered.choices, ["D"])
        XCTAssertEqual(recovered.capsLockPulses, [4])
        XCTAssertNil(recovered.automaticClipboardText)
        for invalid in [text + "\n" + text, text.replacingOccurrences(of: "Google", with: "Other"),
                        text.replacingOccurrences(of: "The World Wide Weh Concortim", with: "Next"),
                        text.replacingOccurrences(of: "Mozilla\nMicrosoft", with: "Microsoft\nMozilla")] {
            XCTAssertTrue(answer.matchingOptions(in: Question(text: invalid, image: image)).capsLockPulses.isEmpty)
        }
    }

    func testQuizPulseLabels() throws {
        for (fields, expected) in [
            (#""answer":"Markup","choices":"B""#, [2]),
            (#""answer":"(c)""#, [3]),
            (#""answer":"Markup","choices":[2]"#, [2]),
            (#""answer":"B","choices":["B","C"]"#, []),
            (#""answer":"Choice B""#, []),
            (#""answer":"ß""#, [])
        ] {
            let json = #"{"question_type":"multiple_choice","confidence":0.95,\#(fields)}"#
            let answer = try Answer.parse(json, model: "fixture", calculation: nil)
            XCTAssertEqual(answer.capsLockPulses, expected, fields)
            XCTAssertNil(answer.automaticClipboardText)
        }
        let duplicate = Answer(summary: "B", explanation: "", choices: ["B", "2"],
                               model: "fixture", confidence: 1, kind: .multipleSelect)
        XCTAssertTrue(duplicate.capsLockPulses.isEmpty)
    }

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

    func testLivePracticeQuiz() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAP_LIVE_TEST"] == "1")
        let service = Ollama()
        let models = try await service.models()
        let model = try XCTUnwrap(models.min { $0.size < $1.size })
        let question = Question(text: "Which number is the square of 3?\n6\n9\n12\n15\nCheck answer")
        let answer = try await service.answer(question, model: model, deep: false)
        XCTAssertEqual(answer.kind, .multipleChoice, answer.clipboardText)
        XCTAssertEqual(answer.capsLockPulses, [2], "\(answer)")
        XCTAssertNil(answer.automaticClipboardText)
    }

    func testLivePracticeDropdown() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAP_LIVE_TEST"] == "1")
        let service = Ollama()
        let models = try await service.models()
        let model = try XCTUnwrap(models.min { $0.size < $1.size })
        let question = Question(text: "Which city is the capital of Japan?",
                                choices: ["Paris", "Tokyo", "Cairo", "Lisbon"], pointerContext: true)
        let answer = try await service.answer(question, model: model, deep: false)
        XCTAssertEqual(answer.summary, "Tokyo")
        XCTAssertEqual(answer.kind, .dropdown)
        XCTAssertEqual(answer.capsLockPulses, [2])
        XCTAssertNil(answer.automaticClipboardText)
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
