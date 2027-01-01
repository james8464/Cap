import XCTest
@testable import CapCore

final class NotationTests: XCTestCase {
    func testNotationKeepsOriginalAndGroupsPowers() {
        let value = "x² + 3×10⁻¹² = 2½"
        XCTAssertEqual(Question.notationHint(value), "x^(2) + 3×10^(-12) = 2 1/2")
        XCTAssertTrue(Question(text: value).inferenceContext(includesImage: true).contains(value))
        XCTAssertNil(Question.notationHint("a/b"))
    }

    func testSpatialHintsRequireTheMatchingImageAndLayout() {
        let frame = CGRect(x: 0.1, y: 0.2, width: 0.2, height: 0.2)
        let layout = TextLayout(regions: [.init(lines: 1...1, frame: frame, isTable: false)], frames: [frame])
        let question = Question(text: "See diagram", layout: layout)
        XCTAssertTrue(question.inferenceContext(includesImage: true).contains("L1=(20,30)"))
        XCTAssertFalse(question.inferenceContext(includesImage: false).contains("L1=("))
        XCTAssertNil(layout.evidence(text: "two\nlines", hasAppDetails: true, spatial: true))
    }

    func testRoutingHonorsVisionAndMemory() {
        let vision = LocalModel(name: "vision", size: 6, capabilities: ["vision"])
        let text = LocalModel(name: "reason", size: 5, capabilities: ["thinking"])
        let big = LocalModel(name: "large", size: 50, capabilities: ["thinking", "vision"])
        let models = [vision, text, big]
        XCTAssertEqual(LocalModel.recommended(in: models, deep: true, question: Question(text: "x²"), memory: 24), text)
        XCTAssertEqual(LocalModel.recommended(in: models, deep: true, question: Question(text: "x²", image: Data([1])), memory: 24), vision)
    }
}
