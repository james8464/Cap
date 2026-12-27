import Foundation

/// Local examples use the same route as typed questions. No model or screenshot is involved.
public enum CountingExample: String, CaseIterable, Sendable {
    case screenshot = "Screenshot"
    case small = "Check by hand"
    case extra = "Extra condition"

    public var question: String {
        switch self {
        case .screenshot:
            "How many 11-element subsets of {1, 2, ..., 36} have no two consecutive integers and have an element sum divisible by 7?"
        case .small:
            "How many 2-element subsets of the integers 1 to 7 have a minimum gap of 3 between selected numbers and have an element sum congruent to 1 modulo 3?"
        case .extra:
            "How many 3-element subsets of the integers 1 to 12 have no two consecutive integers and have a sum divisible by 4 and contain 5?"
        }
    }

    public var hint: String {
        switch self {
        case .screenshot:
            "Try changing 36 to 35. Choosing 36 would have ruled out 35, so removing 36 changes how many choices are left."
        case .small:
            "You can check each pair yourself. The three that work are (1, 6), (2, 5) and (3, 7)."
        case .extra:
            "The calculator can’t require a particular number. Remove “and contain 5” to see what it can count."
        }
    }
}

public enum CountingPractice {
    public enum Outcome: Equatable, Sendable {
        case empty
        case unsupported
        case invalid(String)
        case solved(Answer)
    }

    public static func evaluate(_ text: String) async throws -> Outcome {
        try Task.checkCancellation()
        let question = Question(text: text)
        guard !question.text.isEmpty else { return .empty }
        guard question.text.utf8.count <= 2048 else {
            return .invalid("Try a shorter question. The practice box accepts up to 2,048 bytes.")
        }
        do {
            guard let answer = try Answer.exactCount(for: question) else { return .unsupported }
            return .solved(answer)
        } catch let error as CountError {
            return .invalid(error.localizedDescription)
        }
    }

    /// Compare only a deliberately entered whole number. Inferring a total from prose
    /// would risk grabbing an intermediate step or a number from the question.
    public static func comparison(_ text: String, against expected: UInt64) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let pattern = #"\A(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\z"#
        guard value.range(of: pattern, options: .regularExpression) != nil,
              let total = UInt64(value.replacingOccurrences(of: ",", with: "")) else {
            return "Enter one whole number, with or without thousands commas."
        }
        if total == expected {
            return "The totals agree. Check the explanation separately."
        }
        let difference = max(expected, total) - min(expected, total)
        let direction = total > expected ? "above" : "below"
        return "That’s \(difference.formatted()) \(direction) the calculated count."
    }
}
