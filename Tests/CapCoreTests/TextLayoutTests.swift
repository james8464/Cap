import XCTest
@testable import CapCore

final class TextLayoutTests: XCTestCase {
    private let left = TextLayout.Region(lines: 1...3, frame: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.35), isTable: false)
    private let right = TextLayout.Region(lines: 4...6, frame: CGRect(x: 0.6, y: 0.1, width: 0.3, height: 0.35), isTable: false)
    private let sample = "Which city is in Peru?\nLima\nParis\n\nWhich city is in France?\nLima\nParis"

    func testFocusSeparatesAdjacentQuestionsAndPreservesExplicitDirections() throws {
        let layout = TextLayout(regions: [left, right], focusLine: 4)
        let input = Question(text: sample, hint: "Use one word.", pointerContext: true,
                             screenContext: "[Button] Paris (matches line 6)", layout: layout)
        let prompt = input.inferenceContext(includesImage: false)
        XCTAssertTrue(prompt.contains("question at L4"))
        XCTAssertTrue(prompt.contains("L4│Which city is in France?\nL5│Lima\nL6│Paris"))
        XCTAssertTrue(prompt.contains("top right"))
        XCTAssertLessThan(try XCTUnwrap(prompt.range(of: "Which city is in France?")).lowerBound,
                          try XCTUnwrap(prompt.range(of: "Which city is in Peru?")).lowerBound)
        XCTAssertTrue(prompt.contains("matches line 6"))
        XCTAssertTrue(prompt.hasSuffix("User direction: Use one word."))
        XCTAssertFalse(prompt.contains("nearest the pointer"))
        XCTAssertFalse(prompt.contains("0.35"))
    }

    func testTableTabsKeepLeadingAndTrailingEmptyCellsAcrossEndpointFormats() throws {
        let table = TextLayout.Region(lines: 1...3, frame: .zero, isTable: true)
        let layout = TextLayout(regions: [table])
        let text = "\tNorth\tEast\nOak\t\t30\nElm\t21\t"
        let input = Question(text: text, layout: layout)
        XCTAssertEqual(input.text, text)
        let context = input.inferenceContext(includesImage: false)
        XCTAssertTrue(context.contains("L1│\tNorth\tEast\nL2│Oak\t\t30\nL3│Elm\t21\t"))
        var endpoint = EndpointProfile()
        endpoint.name = "Fixture"
        endpoint.model = "example"
        endpoint.address = "https://example.invalid/chat"
        endpoint.auth = .none
        let request = try EndpointClient.makeRequest(input, profile: endpoint, key: nil, deep: false)
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("Table · Lines"))
        XCTAssertTrue(body.contains("Oak\\t\\t30"))
        XCTAssertFalse(body.contains("image_url"))
    }

    func testInvalidOrStaleMetadataNeverNumbersTheWrongText() {
        let layout = TextLayout(regions: [left, right], focusLine: 4)
        XCTAssertNil(layout.evidence(text: "replacement", hasAppDetails: true))
        XCTAssertNil(layout.frame(of: 0))
        XCTAssertNil(layout.hitTest(.zero, in: .zero))
        XCTAssertNil(layout.focusing(on: 7).focusLine)
        XCTAssertEqual(Question(text: sample).inferenceContext(includesImage: false), sample)
    }

    func testChoiceLabelIsScopedToTheFocusedQuestion() {
        let input = Question(text: sample, layout: TextLayout(regions: [left, right], focusLine: 5))
        let answer = Answer(summary: "Paris", explanation: "", choices: [], model: "fixture",
                            confidence: 1, kind: .multipleChoice)
        XCTAssertEqual(answer.matchingOptions(in: input).choices, ["B"])
        XCTAssertEqual(answer.matchingOptions(in: Question(text: sample)).choices, [])
    }

    func testLiveLocalModelSeparatesNeighboringQuestions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAP_LIVE_TEST"] == "1")
        let service = Ollama()
        let models = try await service.models()
        let model = try XCTUnwrap(models.min { $0.size < $1.size })
        for (line, city) in [(4, "Paris"), (1, "Lima")] {
            let input = Question(text: sample, hint: "Give the city name.", pointerContext: true,
                                 layout: TextLayout(regions: [left, right], focusLine: line))
            let answer = try await service.answer(input, model: model, deep: false)
            XCTAssertTrue(answer.summary.localizedCaseInsensitiveContains(city), answer.clipboardText)
        }
    }
}
