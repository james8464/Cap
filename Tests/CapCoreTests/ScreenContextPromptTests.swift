import XCTest
@testable import CapCore

final class ScreenContextPromptTests: XCTestCase {
    func testContextCanStandAloneAsEvidence() {
        let question = Question(text: "", screenContext: " [Text] Which planet is closest to Earth? ")
        XCTAssertTrue(question.hasInput(includesImage: false))
        XCTAssertTrue(question.inferenceContext(includesImage: false).contains("[Text] Which planet"))
        let blank = Question(text: "", screenContext: " \n ")
        XCTAssertFalse(blank.hasInput(includesImage: false))
        XCTAssertFalse(blank.inferenceContext(includesImage: true).contains("Visible app elements"))
    }

    func testAppEvidenceIsSeparateFromDropdownAndInstructions() throws {
        let question = Question(text: "Which city?", choices: ["Paris", "Tokyo"], hint: "Explain briefly",
                                screenContext: "[Text] Capital of Japan")
        let prompt = question.inferenceContext(includesImage: false)
        let app = try XCTUnwrap(prompt.range(of: "[Text] Capital of Japan"))
        let choices = try XCTUnwrap(prompt.range(of: "1. Paris\n2. Tokyo"))
        XCTAssertLessThan(app.upperBound, choices.lowerBound)
        XCTAssertTrue(prompt.hasSuffix("User direction: Explain briefly"))
        var profile = EndpointProfile()
        profile.name = "Local"
        profile.address = "http://127.0.0.1:11434/v1/chat/completions"
        profile.model = "test"
        profile.auth = .none
        profile.acceptsImages = false
        let request = try EndpointClient.makeRequest(question, profile: profile, key: nil, deep: false)
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("[Text] Capital of Japan"))
        XCTAssertFalse(body.contains("image_url"))
    }
}
